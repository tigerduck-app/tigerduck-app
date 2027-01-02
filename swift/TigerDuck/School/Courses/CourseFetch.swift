import Defaults
import Foundation
import os
import TigerDuckCore

enum CourseFetch {
    /// The Moodle and transcript answers every term of a warm-up shares, with the sign-in they
    /// were read for.
    struct TermAnswers: Sendable {
        let signIn: SignIn
        let moodle: [MoodleEnrolledCourse]?
        let transcript: ScoreReport?
    }

    static func fetchCourses(
        authService: AuthService,
        semester: String = SchoolTerms.ofClasses,
        forceRefresh: Bool = false,
        resendingRoster: Bool = false,
        afterBackendPull: PullGate = { .completed },
        for signIn: SignIn
    ) async -> [SDCourse] {
        await fetchCourses(
            authService: authService,
            semester: semester,
            forceRefresh: forceRefresh,
            resendingRoster: resendingRoster,
            afterBackendPull: afterBackendPull,
            signIn: signIn,
            moodle: { await CourseSources.moodleCourses(for: signIn) },
            transcript: { await CourseSources.transcript(authService: authService, for: signIn) }
        )
    }

    static func fetchTermsInUse(
        _ authService: AuthService, afterBackendPull: @escaping PullGate, for signIn: SignIn
    ) async {
        guard let studentId = authService.storedStudentId else { return }
        let terms = SchoolTerms.inUse
        if terms.contains(where: { CourseSelectionService.needsSchoolSession(studentId: studentId, semester: $0) }) {
            guard await authService.ensureAuthenticated(for: signIn) else { return }
        } else {
            Task { await authService.ensureBackendSignedIn() }
        }
        for term in terms {
            _ = await fetchCourses(authService: authService, semester: term, afterBackendPull: afterBackendPull, for: signIn)
        }
    }

    static func handleLanguageChange() {
        NameAbbrService.shared.clearRawNameCache()
    }

    static func warmAllSemesterCaches(authService: AuthService, for signIn: SignIn) async {
        guard !signIn.isDemo else { return }
        await SemesterCatalog.refreshIfStale()
        let semesters = SemesterCatalog.availableSemesters().filter {
            CourseStore.shared.loadCourses(semester: $0).isEmpty
        }
        await warmTerms(semesters) {
            TermAnswers(
                signIn: signIn,
                moodle: await CourseSources.moodleCourses(for: signIn),
                transcript: await CourseSources.transcript(authService: authService, for: signIn)
            )
        } fetch: { semester, answers in
            _ = await fetchCourses(
                authService: authService,
                semester: semester,
                forceRefresh: false,
                signIn: answers.signIn,
                moodle: { answers.moodle },
                transcript: { answers.transcript }
            )
        }
    }

    static func warmTerms(
        _ semesters: [String],
        shared: () async -> TermAnswers,
        fetch: (_ semester: String, _ answers: TermAnswers) async -> Void
    ) async {
        guard !semesters.isEmpty else { return }
        let answers = await shared()
        for semester in semesters where answers.signIn.isCurrent && !Task.isCancelled {
            await fetch(semester, answers)
        }
    }

    private static func fetchCourses(
        authService: AuthService,
        semester: String,
        forceRefresh: Bool,
        resendingRoster: Bool = false,
        afterBackendPull: PullGate = { .completed },
        signIn: SignIn,
        moodle: () async -> [MoodleEnrolledCourse]?,
        transcript: () async -> ScoreReport?
    ) async -> [SDCourse] {
        guard !signIn.isDemo else { return CourseStore.shared.loadCourses(semester: semester) }
        await SemesterCatalog.refreshIfStale()
        // Course selection is read for the term the catalogue reports open; its list rows carry no
        // term, so `CourseSelectionService` picks the list page that serves it.
        let servesSelectionSemester = semester == SemesterCatalog.selectionSemesterCode()
        let display = CourseStore.shared.currentDisplay()
        let courseApiLanguage = display.language
        let editToken = CourseStore.shared.editToken

        guard !Task.isCancelled else { return [] }

        guard let studentId = authService.storedStudentId,
              let password = authService.storedPassword else {
            return CourseStore.shared.loadCourses(semester: semester)
        }

        let selection = servesSelectionSemester
            ? await CourseSources.selectionCourseNos(authService: authService, studentId: studentId, password: password,
                                                     semester: semester, forceRefresh: forceRefresh, for: signIn)
            : nil
        let listed = servesSelectionSemester ? CourseSelectionService.lastRooms(studentId: studentId, semester: semester) : ListedRooms()
        let courseSelectionNos = selection?.courseNos
        let selectionIsLive = selection?.live ?? false

        let selectionAnswered = courseSelectionNos?.isEmpty == false
        let report = selectionAnswered
            ? NTUSTScoreService.cachedScoreReport(studentId: studentId)?.report
            : await transcript()
        let withdrawn = TermRoster.withdrawnCourseNos(
            listed: selection?.withdrawn ?? [], selectionAnswered: selectionAnswered, report: report, term: semester
        )
        if !Task.isCancelled {
            WithdrawnCourseStore.shared.keep(withdrawn, semester: semester, for: signIn)
            CourseStore.shared.dropWithdrawn(withdrawn, semester: semester, for: signIn)
        }
        let scoreCoursesForSemester = report.map { TermRoster.classRows(of: $0, term: semester) }
        let cachedCourses = CourseStore.shared.loadCourses(semester: semester)
        let rebuilds = TermRoster.rebuildsFromTranscript(report, term: semester, servedBySelection: servesSelectionSemester)
        let term: TermRoster.TermCourseNos? = rebuilds
            ? TermRoster.TermCourseNos(
                courseNos: TermRoster.uniqueCourseNos(scoreCoursesForSemester?.map(\.code) ?? []), selectionRoster: nil
            )
            : TermRoster.termCourseNos(
                selection: courseSelectionNos,
                transcript: scoreCoursesForSemester?.map(\.code),
                cached: cachedCourses.map(\.courseNo),
                dropped: Set(CourseStore.shared.loadSelectionDroppedNos()[semester] ?? [])
            )
        guard term != nil || !withdrawn.isEmpty else { return cachedCourses }

        let keptWithdrawn = WithdrawnCourseStore.shared.load(semester: semester)
        let termNos = term?.courseNos ?? []
        let left = withdrawn.union(keptWithdrawn.map(\.courseNo)).subtracting(termNos).sorted()
        async let lookups = concurrentMap(termNos + left) { @MainActor courseNo in
            (courseNo, await CourseLookupService.lookupResult(
                semester: semester, courseNo: courseNo, language: courseApiLanguage, fresh: forceRefresh
            ))
        }
        let moodleAll = await moodle()
        // Numeric ids for `SDCourse.moodleDeepLink`: Moodle Mobile rejects `?idnumber=`.
        if let moodleAll, !Task.isCancelled {
            CourseLookup.replaceMoodleCourseIds(of: moodleAll, for: signIn)
        }

        let moodleByNo = Dictionary(
            (moodleAll ?? []).compactMap { course -> (String, MoodleEnrolledCourse)? in
                guard course.semester == semester, !course.courseNo.isEmpty else { return nil }
                return (course.courseNo, course)
            },
            uniquingKeysWith: { first, _ in first }
        )

        let scoreByNo = Dictionary(
            (scoreCoursesForSemester ?? []).map { ($0.code, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let cachedByNo = Dictionary(
            (cachedCourses + keptWithdrawn).map { ($0.courseNo, CourseData($0)) },
            uniquingKeysWith: { first, _ in first }
        )

        var answers: [(data: CourseData?, found: Bool)] = []
        for (courseNo, lookup) in await lookups {
            let queried = (try? lookup.get()) ?? []
            let data = await CourseDetails.refreshedCourseData(
                courseNo: courseNo,
                semester: semester,
                cached: cachedByNo[courseNo],
                moodle: moodleByNo[courseNo],
                grade: scoreByNo[courseNo],
                rooms: listed.rooms(of: courseNo, queried: queried),
                display: display
            ) { try lookup.get() }
            answers.append((data, !queried.isEmpty))
        }
        guard await afterBackendPull() == .completed else { return CourseStore.shared.loadCourses(semester: semester) }
        if !Task.isCancelled {
            WithdrawnCourseStore.shared.saveLookedUp(
                answers.dropFirst(termNos.count).compactMap { $0.data?.course(in: semester) },
                semester: semester, display: display, since: editToken, for: signIn
            )
        }
        guard let term else { return cachedCourses }
        let looked = answers.prefix(termNos.count).compactMap { item in
            item.data.map { TermRoster.LookedUpCourse(course: $0.course(in: semester), lookup: item.found ? .found : .fallback) }
        }
        if let roster = term.selectionRoster, !Task.isCancelled {
            CourseStore.shared.recordRoster(.courseSelection(roster), semester: semester, for: signIn)
            if selectionIsLive { CourseStore.shared.forgetServerDrops(listedIn: roster, semester: semester, for: signIn) }
        }

        let pastTerm = !rebuilds ? nil : TermRoster.rebuiltPastTerm(
            looked, unreadable: report.map { TermRoster.unreadableClassRows(of: $0, term: semester).map(\.code) } ?? [],
            cached: cachedCourses,
            others: Array(moodleByNo.keys) + (report?.courses.filter { $0.term == semester }.map(\.code) ?? []),
            userAdded: CourseStore.shared.loadUserAddedCourses().filter { CourseStore.userAddedCourse($0, belongsTo: semester) }
        )
        let drawn = pastTerm?.courses ?? TermRoster.drawnCourses(
            looked.map(\.course), fromSelection: term.selectionRoster != nil, cached: Set(cachedByNo.keys)
        )

        guard !Task.isCancelled, signIn.isCurrent else {
            return CourseStore.shared.loadCourses(semester: semester)
        }
        guard case .save(let courses) = TermRoster.savedCourses(
            drawn, pastTerm: pastTerm != nil, live: selectionIsLive && term.selectionRoster != nil,
            dropped: CourseStore.shared.loadServerDroppedNos(semester: semester)
        ) else { return cachedCourses }
        if let pastTerm {
            CourseStore.shared.recordRoster(
                .finalTranscript(pastTerm.roster, alsoListed: pastTerm.dropping), semester: semester, for: signIn
            )
        }
        guard CourseStore.shared.saveFetchedCourses(
            courses, semester: semester, display: display, since: editToken, for: signIn
        ) else {
            return CourseStore.shared.loadCourses(semester: semester)
        }
        CourseUpload.uploadVisibleCourses(
            courses, semester: semester, hidden: Set(CourseStore.shared.loadDeletedCourseNos()),
            roster: TermRoster.uploadedRoster(selection: term.selectionRoster, live: selectionIsLive, pastTerm: pastTerm?.roster),
            resendingRoster: resendingRoster, for: signIn, to: CourseUpload.courseUploader
        )
        return courses
    }

    static func record(
        _ status: ServerStatus,
        for server: ServerKind,
        note: String? = nil,
        round signIn: SignIn,
        tracker: ServerStatusTracker = .shared
    ) {
        guard signIn.isCurrent else { return }
        tracker.set(status, for: server, note: note)
    }
}
