import Defaults
import Foundation
import TigerDuckCore

/// The account App Store review signs in with: `demo.json`'s made-up student, whom no server knows.
struct DemoAccount: AccountScoped {
    let fixture: DemoFixture?
    var stores = DemoStores()
    var language: () -> DemoLanguage = { .shown }
    var now: () -> Date = { AppClock.now() }

    static let app = DemoAccount(fixture: .bundled)

    func matches(studentId: String, password: String) -> Bool {
        fixture?.matches(studentId: studentId, password: password) ?? false
    }

    @discardableResult
    func startSignIn(in session: AccountSession) -> SignIn {
        let signIn = session.startDemoSignIn()
        Defaults[stores.demoSignedIn, for: signIn] = true
        stores.turnOffSync(signIn)
        stores.statuses.showDemo(for: signIn)
        return signIn
    }

    func enter(for signIn: SignIn) {
        guard let fixture, signIn.isDemo else { return }
        NTUSTSessionManager.shared.markLoginSuccess(for: signIn)
        importClassmates(of: fixture, for: signIn)
        let penPals = penPals(of: fixture)
        stores.classmates.update(for: signIn) { people in
            people += penPals.filter { penPal in !people.contains { Self.isPenPal(penPal.studentId, $0) } }
        }
        write(fixture, for: signIn)
        makeChoices(of: fixture, for: signIn)
        if fixture.libraryQr?.fakeLoggedIn == true, !stores.libraryIsKept() {
            stores.signInLibrary(fixture.normalizedStudentId, fixture.libraryPassword)
        }
    }

    /// What the student chose, which `resume` leaves as it was changed since.
    private func makeChoices(of fixture: DemoFixture, for signIn: SignIn) {
        for course in fixture.courses ?? [] {
            guard let name = course.customName else { continue }
            for language in DemoLanguage.allCases {
                let edit = CourseEdit.rename(courseNo: course.courseNo, name: name.text(in: language), locale: language.rawValue)
                stores.courses.apply(edit, for: signIn)
            }
        }
        let picked = report(of: fixture)?.courses.compactMap { course in course.manualGrade.map { (course.manualGradeKey, $0.rawValue) } }
        Defaults[stores.manualGrades, for: signIn] = Dictionary(picked ?? [], uniquingKeysWith: { first, _ in first })
    }

    static func resumeAtLaunch(in session: AccountSession) {
        URLProtocol.registerClass(DemoRequestRefusal.self)
        app.resume(in: session)
    }

    func resume(in session: AccountSession) {
        guard let fixture else { return }
        let current = session.signIns.currentSignIn
        guard let kept = storedAccountIsDemoIfReadable() else {
            if Defaults[stores.demoSignedIn], !current.isDemo {
                showUnstored(of: fixture, for: startSignIn(in: session))
            }
            return
        }
        if kept, !current.isDemo {
            write(fixture, for: startSignIn(in: session))
        } else if !kept, Defaults[stores.demoSignedIn] || current.isDemo {
            if current.isDemo { session.endSignIn() }
            leave(for: session.signIns.currentSignIn, afterCurrentDemo: current.isDemo)
        }
    }

    private func storedAccountIsDemoIfReadable() -> Bool? {
        do {
            guard let studentId = try KeychainManager.loadStringIfReadable(key: AppConstants.KeychainKeys.studentId),
                  let password = try KeychainManager.loadStringIfReadable(key: AppConstants.KeychainKeys.password)
            else { return false }
            return matches(studentId: studentId, password: password)
        } catch {
            return nil
        }
    }

    static func forgetAccount(in storage: AccountStorage) {
        Defaults.reset(.demoSignedIn)
    }

    /// Ends what the demo keeps outside the stores a sign-out clears, writing for `signIn`, the one
    /// after the demo's. Each step can run again, and the demo stays marked until the last, so the
    /// next launch's `resume` finishes an end cut short.
    func leave(for signIn: SignIn, afterCurrentDemo: Bool) {
        if afterCurrentDemo { stores.statuses.reset() }
        stores.keepCourseChanges(Data(), signIn)
        stores.showStoredClubs()
        if let fixture { stores.dropScores(fixture.normalizedStudentId) }
        stores.signOutServices()
        Defaults.reset(stores.demoSignedIn)
    }

    func write(_ fixture: DemoFixture, for signIn: SignIn) {
        let language = language()
        let semester = CourseSelectionService.currentSemesterCode()
        let moodle = fixture.moodle?.courses(in: language) ?? DemoMoodleCourses(ownMemberId: 0, courses: [], files: [:])
        writeCourses(fixture.courses ?? [], on: moodle, semester: semester, for: signIn)
        writeEarlierCourses(of: fixture, semester: semester, for: signIn)
        let assignments = (fixture.assignments ?? []).compactMap { $0.assignment(in: language, on: moodle) }
        let context = stores.moodle(fixture.normalizedStudentId, signIn)
        _ = AssignmentAnswers.persistRound(
            assignments, records: moodle.records(listed: assignments), closed: [:], answered: [:],
            account: context.account, fetchedAt: now(), assignments: context.assignments, moodle: context.cache,
            rounds: stores.rounds, for: signIn
        )
        for course in moodle.courses {
            context.cache.saveMoodleData(
                MoodleCourseGrades(items: course.grades), fetchedAt: now(),
                name: MoodleCourseGrades.cacheName(courseId: course.moodleId), account: context.account, for: signIn
            )
        }
        let courseNames = Dictionary(
            (fixture.courses ?? []).map { ($0.courseNo, $0.name.text(in: language)) }, uniquingKeysWith: { first, _ in first }
        )
        let scores = report(of: fixture)
        let requests = fixture.penPalRequests?.requests(in: language).waiting ?? []
        let penPals = stores.classmates.people.compactMap(InboxItem.init(paired:))
        let grades = scores.flatMap { fixture.scores?.inboxItems(of: $0) } ?? []
        let onMoodle = moodle.inboxItems(listed: assignments, courseNames: courseNames, now: now())
        stores.showInbox(requests.map(InboxItem.init) + penPals + grades + onMoodle, signIn)
        let school = (fixture.calendar ?? []).enumerated().compactMap { $1.event(index: $0) }
        let kept = context.assignments.loadCalendarEvents().filter { $0.source == .moodle }
        _ = context.assignments.saveCalendarEvents(kept + school, for: signIn)
        stores.keepBulletins((fixture.bulletins ?? []).enumerated().map { $1.detail(index: $0) }, signIn)
        let changes = CourseChangesDTO(term: semester, changes: (fixture.courseChanges ?? []).map { $0.row(from: now()) })
        stores.keepCourseChanges((try? JSONEncoder().encode(changes)) ?? Data(), signIn)
        if let scores { stores.keepScores(scores, fixture.normalizedStudentId, signIn) }
        if let department = fixture.department { stores.keepDepartment(department, now(), signIn) }
        refreshPenPals(of: fixture, for: signIn)
        showUnstored(of: fixture, for: signIn)
    }

    private func penPals(of fixture: DemoFixture) -> [ImportedPerson] {
        let semester = CourseSelectionService.currentSemesterCode()
        return (fixture.penPals ?? []).map { $0.person(in: language(), semester: semester, now: now()) }
    }

    /// Replaces what a stored pen pal shares, so that it matches the assignments shown with it, and
    /// leaves the nickname, the place in the switcher and the permissions as the student set them.
    private func refreshPenPals(of fixture: DemoFixture, for signIn: SignIn) {
        let penPals = penPals(of: fixture)
        stores.classmates.update(for: signIn) { people in
            for penPal in penPals {
                guard let shared = penPal.penPal,
                      let index = people.firstIndex(where: { Self.isPenPal(penPal.studentId, $0) }) else { continue }
                people[index].terms = penPal.terms
                people[index].penPal?.colors = shared.colors
                people[index].penPal?.clubs = shared.clubs
            }
        }
    }

    private func report(of fixture: DemoFixture) -> ScoreReport? {
        fixture.scores?.report(
            in: language(), currentTerm: CourseSelectionService.currentSemesterCode(),
            enrolledCredits: (fixture.courses ?? []).compactMap(\.credits).reduce(0, +)
        )
    }

    private static func isPenPal(_ studentId: String?, _ person: ImportedPerson) -> Bool {
        person.penPal != nil && person.studentId == studentId
    }

    /// The clubs, the pen pals' assignments and the pen pal requests live in memory only, so a launch
    /// behind the lock screen, which writes nothing else, shows them again.
    private func showUnstored(of fixture: DemoFixture, for signIn: SignIn) {
        let language = language()
        let clubs = fixture.clubs ?? []
        stores.showClubs(clubs.map { $0.card(in: language) }, clubs.flatMap { $0.activities(in: language, from: now()) })
        stores.showSubscribedClubs(clubs.filter { $0.subscribed == true }.map(\.id), signIn)
        if let requests = fixture.penPalRequests { stores.showPenPalRequests(requests.requests(in: language), signIn) }
        for penPal in fixture.penPals ?? [] {
            let listed = stores.classmates.people.first { Self.isPenPal(penPal.studentId, $0) }
            let semester = listed?.terms.first?.semester ?? CourseSelectionService.currentSemesterCode()
            stores.showPenPalAssignments(penPal.shared(in: language, semester: semester), listed?.id ?? penPal.id)
        }
    }

    private func writeCourses(
        _ courses: [DemoFixture.Course], on moodle: DemoMoodleCourses, semester: String, for signIn: SignIn
    ) {
        let onMoodle = Set(moodle.courses.map(\.courseNo))
        for language in DemoLanguage.allCases {
            let saved = courses.map { $0.course(in: language, semester: semester, onMoodle: onMoodle.contains($0.courseNo)) }
            guard stores.courses.saveCourses(saved, semester: semester, language: language.rawValue, for: signIn) else {
                return
            }
        }
        for course in courses {
            guard let hex = course.pickedHex else { continue }
            stores.colors.pick(hex, courseNo: course.courseNo, palette: TigerDuckTheme.coursePaletteHexes, for: signIn)
        }
        let context = stores.moodle(fixture?.normalizedStudentId ?? "", signIn)
        let ids = moodle.courses.map { (SDCourse.normalizedMoodleId(semester + $0.courseNo), $0.moodleId) }
        context.cache.replaceMoodleCourseIdMap(
            context.cache.loadMoodleCourseIdMap().merging(ids, uniquingKeysWith: { _, demo in demo }),
            enrolled: context.cache.loadEnrolledMoodleCourseIds().union(moodle.courses.map(\.moodleId)), for: signIn
        )
    }

    private func writeEarlierCourses(of fixture: DemoFixture, semester: String, for signIn: SignIn) {
        let withdrawn = (fixture.withdrawnCourses ?? []).map { $0.course(in: language(), semester: semester, onMoodle: false) }
        stores.withdrawn.forget(semester: semester, for: signIn)
        stores.withdrawn.keep(Set(withdrawn.map(\.courseNo)), semester: semester, known: withdrawn, for: signIn)
        guard let current = AcademicTerm(code: semester) else { return }
        for term in fixture.pastTerms ?? [] {
            let code = current.regular(termsAgo: term.termsAgo).code
            writeCourses(term.courses, on: DemoMoodleCourses(ownMemberId: 0, courses: [], files: [:]), semester: code, for: signIn)
        }
    }

    private func importClassmates(of fixture: DemoFixture, for signIn: SignIn) {
        let language = language()
        let semester = CourseSelectionService.currentSemesterCode()
        let sharedAt = TaipeiTime.calendar.dateInterval(of: .minute, for: now())?.start
        for classmate in fixture.classmates ?? [] {
            let courses = classmate.courses ?? []
            let code = ClassTableShareCode(
                format: .tigerDuck, studentId: classmate.studentId, sharedAt: sharedAt,
                terms: [ClassTableShareCode.Term(semester: semester, courseNos: courses.map(\.courseNo))]
            )
            let tables = [semester: courses.map { $0.course(in: language, semester: semester, onMoodle: false) }]
            stores.classmates.add(
                code, nickname: classmate.nickname.text(in: language), courses: tables, importedAt: now(), for: signIn
            )
        }
    }
}

struct DemoStores {
    var courses: CourseStore = .shared
    var withdrawn: WithdrawnCourseStore = .shared
    var colors: CourseColorStore = .shared
    var rounds: AssignmentRounds = .shared
    var classmates: ImportedClassTableStore = .shared
    var statuses: ServerStatusTracker = .shared
    var demoSignedIn: AccountKey<Bool> = .demoSignedIn
    var manualGrades: AccountKey<[String: String]> = .manualGrades
    var moodle: (_ account: String, _ signIn: SignIn) -> MoodleCacheContext = {
        MoodleCacheContext(account: $0, cache: .shared, signIn: $1)
    }
    var showInbox: (_ items: [InboxItem], _ signIn: SignIn) -> Void = { items, signIn in
        InboxStore.shared.update(for: signIn) { $0.replace(with: items) }
    }
    var keepBulletins: (_ bulletins: [BulletinAPI.BulletinDetail], _ signIn: SignIn) -> Void = {
        BulletinFeed.keep($0, for: $1)
    }
    var keepCourseChanges: (_ feed: Data, _ signIn: SignIn) -> Void = { CourseChangeStore.shared.replaceFeed($0, for: $1) }
    var keepScores: (_ report: ScoreReport, _ studentId: String, _ signIn: SignIn) -> Void = {
        NTUSTScoreService.keep($0, studentId: $1, for: $2)
    }
    var keepDepartment: (_ name: String, _ checkedAt: Date, _ signIn: SignIn) -> Void = {
        SchoolAccountKeys.noteDepartment($0, checkedAt: $1, for: $2)
    }
    var showClubs: (_ clubs: [ClubCard], _ activities: [ClubActivity]) -> Void = {
        ClubDirectory.shared.show($0)
        ClubActivities.shared.show($1)
    }
    var showPenPalAssignments: (_ assignments: [PenPalAPI.Assignment], _ id: UUID) -> Void = {
        PenPalRefresh.shared.show($0, of: $1)
    }
    var showPenPalRequests: (_ requests: PenPalAPI.Requests, _ signIn: SignIn) -> Void = { requests, signIn in
        #if os(iOS)
        PenPalRequestStore.shared.show(requests, for: signIn)
        #endif
    }
    var showStoredClubs: () -> Void = {
        ClubSubscriptions.shared.showStored()
        ClubDirectory.shared.showStored()
        ClubActivities.shared.showStored()
    }
    var dropScores: (_ studentId: String) -> Void = { NTUSTScoreService.invalidateCache(studentId: $0) }
    var signOutServices: () -> Void = {
        if LibraryService.keepsDemoLibrary { LibraryService.signOutLibraryOnly() }
        #if os(iOS)
        if MailAccountManager.shared.isDemo { MailAccountManager.shared.logout() }
        #endif
    }
    var showSubscribedClubs: (_ ids: [Int], _ signIn: SignIn) -> Void = { ClubSubscriptions.shared.showDemo($0, for: $1) }
    var turnOffSync: (SignIn) -> Void = { CloudSyncPreference.turnOffForDemo($0) }
    var libraryIsKept: () -> Bool = { LibraryService.storedUsername != nil }
    var signInLibrary: (_ username: String, _ password: String) -> Void = {
        LibraryService.saveCredentials(username: $0, password: $1)
    }
}
