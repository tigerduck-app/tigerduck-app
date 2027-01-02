import CoreGraphics
import Defaults
import Foundation
import os
import Testing
import TigerDuckCore
import UserNotifications
@testable import TigerDuck

/// Each test signs in on a series of its own: while the app's school sign-in is the demo, the
/// app's sessions refuse every request in the process.
@Suite("Store-review demo account")
@MainActor
struct DemoAccountTests {
    private nonisolated final class KeyAtSaveKeychain: KeychainStore, @unchecked Sendable {
        private let stored = LockablePhoneKeychain()
        private let key: AccountKey<Bool>
        private let lock = NSLock()
        private var keySetAtSave: [String: Bool] = [:]

        init(recording key: AccountKey<Bool>) {
            self.key = key
        }

        func keyWasSet(whenSaving item: String) -> Bool? { lock.withLock { keySetAtSave[item] } }

        func object(forKey key: String) throws -> Data { try stored.object(forKey: key) }

        func setObject(_ object: Data, forKey item: String) throws {
            let isSet = Defaults[key]
            lock.withLock { keySetAtSave[item] = isSet }
            try stored.setObject(object, forKey: item)
        }

        func removeObject(forKey key: String) throws { try stored.removeObject(forKey: key) }

        func removeAllObjects() throws { try stored.removeAllObjects() }
    }

    static let studentId = "B11308964"
    private static let schoolPassword = "its-my-duty"
    private static let libraryPassword = "its-my-duty"

    final class Calls {
        var syncTurnedOff = 0
        var library: [String] = []
        var department: String?
        var schoolSignIns = 0
        var courseChanges: [Data] = []
        var clubs: [ClubCard] = []
        var clubActivities: [ClubActivity] = []
        var penPalAssignments: [UUID: [PenPalAPI.Assignment]] = [:]
        var penPalRequests: PenPalAPI.Requests?
        var subscribedClubs: [Int] = []
        var storedClubsShown = 0
        var servicesSignedOut = 0
    }

    @MainActor
    final class Folder {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("DemoAccountTests-\(UUID().uuidString)", isDirectory: true)
        lazy var cache = TestCache(folders: CacheFolders(root: root))
        lazy var classmates = ImportedClassTableStore(
            fileURL: root.appendingPathComponent("imported.json"), signedInStudentId: { DemoAccountTests.studentId }
        )
        let suiteName = "DemoAccountTests-\(UUID().uuidString)"
        lazy var demoSignedIn = AccountKey<Bool>("demoSignedIn", default: false, suite: UserDefaults(suiteName: suiteName)!)
        lazy var manualGrades = AccountKey<[String: String]>("manualGrades", default: [:], suite: UserDefaults(suiteName: suiteName)!)

        deinit {
            try? FileManager.default.removeItem(at: root)
            UserDefaults().removePersistentDomain(forName: suiteName)
        }
    }

    static var subscribedClubs: [Int] { (DemoFixture.bundled?.clubs ?? []).filter { $0.subscribed == true }.map(\.id) }

    @Test("the demo comes with grades and a course name the student picked, and a later launch keeps what they changed")
    func theStudentsChoicesComeOnce() async throws {
        let folder = Folder()
        let demo = Self.account(folder)
        let courses = try #require(demo.fixture?.scores?.terms?.first { $0.termsAgo == 0 }?.courses)
        let term = SchoolTerms.byDate
        let picks = Dictionary(uniqueKeysWithValues: courses.compactMap { course in
            course.manualGrade.map { ("\(term)-\(course.code)", $0.rawValue) }
        })
        let signIn = demo.startSignIn(in: AccountSession(signIns: SignInSeries()))

        await withExclusiveRealDefaults {
            let saved = Defaults[.ssoLoginTimestamp]
            defer { Defaults[.ssoLoginTimestamp, for: testSignIn] = saved }
            demo.enter(for: signIn)
        }
        #expect((2...3).contains(picks.count) && Defaults[folder.manualGrades] == picks)
        let pending = courses.filter { $0.status == GradeStatus.pending.rawValue }
        #expect(pending.count > picks.count, "some are still to pick")
        let renamed = try #require(folder.cache.courses.loadCourseCustomNames().keys.first)

        let changed = try #require(picks.keys.sorted().first)
        Defaults[folder.manualGrades, for: signIn][changed] = nil
        folder.cache.courses.apply(.rename(courseNo: renamed, name: "Mine", locale: "en"), for: signIn)
        demo.write(try #require(demo.fixture), for: signIn)

        #expect(Defaults[folder.manualGrades] == picks.filter { $0.key != changed })
        #expect(folder.cache.courses.loadCourseCustomNames()[renamed]?["en"] == "Mine")
    }

    @Test("everything the file points at is in the file")
    func everyReferenceResolves() throws {
        let fixture = try #require(DemoFixture.bundled)
        let courses = Dictionary(uniqueKeysWithValues: try #require(fixture.courses).map { ($0.courseNo, $0) })
        let moodle = try #require(fixture.moodle?.courses)
        let assignments = try #require(fixture.assignments)
        let clubs = Set((fixture.clubs ?? []).map(\.id))
        let penPals = try #require(fixture.penPals)

        #expect(moodle.map(\.courseNo) == fixture.courses?.map(\.courseNo))
        let onMoodle = moodle.flatMap { course in (course.assignments ?? []).map { "\(course.courseNo) \($0.id)" } }
        #expect(assignments.map { "\($0.courseNo) \($0.id)" }.sorted() == onMoodle.sorted())
        for course in moodle {
            let members = Dictionary(uniqueKeysWithValues: (course.members ?? []).map { ($0.id, $0) })
            let posts = (course.forums ?? []).flatMap { $0.discussions ?? [] }.flatMap { $0.posts ?? [] }
            let written = (course.announcements ?? []).map { ($0.authorId, $0.author) } + posts.map { ($0.authorId, $0.author) }
            for case (let id?, let author?) in written {
                let member = try #require(members[id], "\(course.courseNo) has no member \(id)")
                #expect(member.name.text(in: .zh).hasSuffix(author.text(in: .zh)))
            }
            #expect(Set(posts.compactMap(\.parent)).isSubset(of: posts.map(\.id)))
            #expect(Set((course.grades ?? []).compactMap(\.cmid)).isSubset(of: (course.assignments ?? []).compactMap(\.cmid)))
            #expect(members[try #require(fixture.moodle?.ownMemberId)]?.idNumber == Self.studentId)
            let students = (course.members ?? []).filter { $0.role == "student" }.count
            #expect(courses[course.courseNo]?.students == students, "\(course.courseNo)'s sheet and its member list agree")

            let friends = (fixture.classmates ?? []).map { ($0.studentId, $0.courses ?? []) } + penPals.map { ($0.studentId, $0.courses ?? []) }
            for (studentId, taken) in friends where !taken.isEmpty {
                let isMember = (course.members ?? []).contains { $0.idNumber == studentId && $0.role == "student" }
                #expect(taken.contains { $0.courseNo == course.courseNo } == isMember, "\(studentId) in \(course.courseNo)")
            }
        }
        for change in fixture.courseChanges ?? [] {
            let periods = try #require(courses[change.courseNo]?.schedule?[String(change.weekday)])
            #expect(Set(change.periods ?? []).isSubset(of: periods))
        }
        for penPal in penPals {
            #expect(Set((penPal.clubs ?? []).map(\.id)).isSubset(of: clubs))
            #expect(Set((penPal.assignments ?? []).map(\.courseNo)).isSubset(of: (penPal.courses ?? []).map(\.courseNo)))
            for shared in penPal.assignments ?? [] {
                guard let own = assignments.first(where: { $0.id == String(shared.id) }) else { continue }
                #expect((own.courseNo, own.due) == (shared.courseNo, shared.due))
                #expect(DemoLanguage.allCases.allSatisfy { own.title.text(in: $0) == shared.title.text(in: $0) })
            }
        }
        let now = try #require(fixture.scores?.terms?.first { $0.termsAgo == 0 }?.courses)
        let withdrawn = (fixture.withdrawnCourses ?? []).map(\.courseNo)
        #expect(now.map(\.code) == (fixture.courses ?? []).map(\.courseNo) + withdrawn)
        #expect(fixture.courseEvaluations?.courses.map(\.courseNo) == now.map(\.code))
        #expect(Set(now.filter { $0.status == GradeStatus.withdrew.rawValue }.map(\.code)) == Set(withdrawn))
        for term in fixture.pastTerms ?? [] {
            let graded = try #require(fixture.scores?.terms?.first { $0.termsAgo == term.termsAgo }?.courses).map(\.code)
            #expect(Set(term.courses.map(\.courseNo)).isSubset(of: graded))
        }
    }

    static func demoSignIn() -> SignIn {
        let signIns = SignInSeries()
        signIns.startDemo()
        return signIns.currentSignIn
    }

    static func account(_ folder: Folder, statuses: ServerStatusTracker = ServerStatusTracker(),
                                calls: Calls = Calls(), courseChanges: ((Data, SignIn) -> Void)? = nil) -> DemoAccount {
        let cache = folder.cache
        let stores = DemoStores(
            courses: cache.courses, withdrawn: WithdrawnCourseStore(folders: cache.folders, courses: cache.courses),
            colors: CourseColorStore(files: cache.colors), rounds: AssignmentRounds(), classmates: folder.classmates,
            statuses: statuses, demoSignedIn: folder.demoSignedIn, manualGrades: folder.manualGrades,
            moodle: { MoodleCacheContext(account: $0, cache: cache.moodle, assignments: cache.assignments, signIn: $1) },
            showInbox: { items, signIn in InboxStore(folders: cache.folders).update(for: signIn) { $0.replace(with: items) } },
            keepBulletins: { BulletinFeed.keep($0, files: cache.bulletins, for: $1) },
            keepCourseChanges: courseChanges ?? { feed, _ in calls.courseChanges.append(feed) },
            keepScores: { NTUSTScoreService.keep($0, studentId: $1, files: ScoreReportFiles(folders: cache.folders), for: $2) },
            keepDepartment: { name, _, _ in calls.department = name },
            showClubs: { clubs, activities in
                calls.clubs = clubs
                calls.clubActivities = activities
            },
            showPenPalAssignments: { assignments, id in calls.penPalAssignments[id] = assignments },
            showPenPalRequests: { requests, _ in calls.penPalRequests = requests },
            showStoredClubs: { calls.storedClubsShown += 1 },
            dropScores: { NTUSTScoreService.invalidateCache(studentId: $0, files: ScoreReportFiles(folders: cache.folders)) },
            signOutServices: { calls.servicesSignedOut += 1 },
            showSubscribedClubs: { ids, _ in calls.subscribedClubs = ids },
            turnOffSync: { _ in calls.syncTurnedOff += 1 },
            libraryIsKept: { false },
            signInLibrary: { username, _ in calls.library.append(username) }
        )
        return DemoAccount(fixture: .bundled, stores: stores, language: { .en })
    }

    @Test("the bundled demo.json decodes with the Android file's credentials and sections")
    func bundledFileDecodes() throws {
        let url = try #require(Bundle.main.url(forResource: "demo", withExtension: "json"))
        let raw = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(Set(raw.keys) == [
            "anchor", "studentId", "department", "school-password", "library-password", "mail", "libraryQr", "courses", "withdrawnCourses",
            "pastTerms", "classmates", "penPals", "penPalRequests", "assignments", "bulletins", "calendar", "courseChanges", "scores",
            "clubs", "moodle", "emptyClassroom", "informationSystem", "courseEvaluations",
        ])

        let fixture = try #require(DemoFixture.load(from: .main))
        for (name, value) in Mirror(reflecting: fixture).children {
            #expect((value as? [Any])?.isEmpty != true, "\(name ?? "") is empty")
            #expect(Mirror(reflecting: value).displayStyle != .optional || Mirror(reflecting: value).children.count == 1, "\(name ?? "") is missing")
        }
        #expect(fixture.studentId == Self.studentId)
        #expect(fixture.schoolPassword == Self.schoolPassword)
        #expect(fixture.libraryPassword == Self.libraryPassword)
        #if os(iOS)
        let mail = try #require(MailDemoFixture.load(from: .main, in: .en))
        #expect(mail.studentId == Self.studentId)
        #expect(mail.password == Self.schoolPassword)
        #expect(MailFolderRole.allCases.allSatisfy { mail.folders[$0.imapName]?.isEmpty == false })
        #endif
    }

    @Test("the demo credentials match, the ID as the sign-in writes it, and other credentials do not")
    func demoCredentialsMatch() throws {
        let fixture = try #require(DemoFixture.bundled)

        #expect(fixture.matches(studentId: " \(Self.studentId.lowercased()) ", password: Self.schoolPassword))
        #expect(!fixture.matches(studentId: Self.studentId, password: Self.schoolPassword + "x"))
        #expect(!fixture.matches(studentId: "B11000000", password: Self.schoolPassword))
        #expect(fixture.matchesLibrary(username: Self.studentId.lowercased(), password: Self.libraryPassword))
        #expect(!fixture.matchesLibrary(username: Self.studentId, password: "password"))
        #expect(DemoFixture.isDemoLibrary(Self.studentId, Self.libraryPassword))
        #expect(!DemoFixture.isDemoLibrary(Self.studentId, nil))
    }

    @Test("signing in with the demo credentials starts a demo sign-in, kept before its credentials, and never asks the school")
    func demoCredentialsStartTheDemo() async {
        let folder = Folder()
        let calls = Calls()
        let keychain = KeyAtSaveKeychain(recording: folder.demoSignedIn)
        let auth = AuthService(
            session: AccountSession(signIns: SignInSeries()), keychainHasCredentials: { false },
            notificationCenter: NotificationCenter(),
            schoolSignIn: { _, _, _ in
                calls.schoolSignIns += 1
                return true
            },
            demo: Self.account(folder, calls: calls)
        )
        #if os(iOS)
        auth.accountNotifications = DeliveredNotificationsStub()
        #endif

        await withExclusiveRealDefaults { () async -> Void in
            let saved = (Defaults[.ssoLoginTimestamp], Defaults[.ntustCredentialsPresent])
            defer {
                Defaults[.ssoLoginTimestamp, for: testSignIn] = saved.0
                Defaults[.ntustCredentialsPresent, for: testSignIn] = saved.1
            }
            await SecureStore.$sharedForTesting.withValue(keychain) { () async -> Void in
                #expect(await auth.login(studentId: Self.studentId.lowercased(), password: Self.schoolPassword))
                #expect(auth.storedStudentId == Self.studentId)
                #expect(Defaults[auth.deps.demo.stores.demoSignedIn])
            }
        }

        #expect(keychain.keyWasSet(whenSaving: AppConstants.KeychainKeys.studentId) == true)
        #expect(keychain.keyWasSet(whenSaving: AppConstants.KeychainKeys.password) == true)
        #expect(auth.session.signIns.currentSignIn.isDemo)
        #expect(calls.schoolSignIns == 0)
        #expect(calls.syncTurnedOff == 1)
    }

    @Test("other credentials sign in at the school, and not as the demo")
    func otherCredentialsSignInAtTheSchool() async {
        let calls = Calls()
        let auth = AuthService(
            session: AccountSession(signIns: SignInSeries()), keychainHasCredentials: { false },
            notificationCenter: NotificationCenter(),
            schoolSignIn: { _, _, _ in
                calls.schoolSignIns += 1
                return false
            },
            demo: Self.account(Folder(), calls: calls)
        )

        await SecureStore.$sharedForTesting.withValue(MemoryKeychain.locked()) {
            _ = await auth.login(studentId: Self.studentId, password: Self.libraryPassword + "x")
        }

        #expect(calls.schoolSignIns == 1)
        #expect(!auth.session.signIns.currentSignIn.isDemo)
    }

    @Test("the file's student lands in the stores the fetches fill")
    func fixtureLandsInTheStores() async throws {
        let folder = Folder()
        let statuses = ServerStatusTracker()
        let calls = Calls()
        let account = Self.account(folder, statuses: statuses, calls: calls)
        let fixture = try #require(account.fixture)
        let signIn = account.startSignIn(in: AccountSession(signIns: SignInSeries()))
        let semester = "1151"

        await withExclusiveRealDefaults {
            let saved = Defaults[.ssoLoginTimestamp]
            defer { Defaults[.ssoLoginTimestamp, for: testSignIn] = saved }
            SchoolTerms.withTerms(byDate: semester) { account.enter(for: signIn) }
        }

        let cache = folder.cache
        let courses = cache.courses.loadCourses(semester: semester)
        let listed = try #require(fixture.courses)
        #expect(courses.map(\.courseNo) == listed.map(\.courseNo))
        #expect(courses.map { "\($0.enrolledCount) / \($0.maxCount)" } == listed.map { "\($0.students ?? -1) / \($0.capacity ?? -1)" })
        for course in try #require(fixture.moodle?.courses) {
            #expect(courses.first { $0.courseNo == course.courseNo }?.moodleIdNumber == semester + course.courseNo)
            #expect(cache.moodle.lookupMoodleCourseId(idnumber: semester + course.courseNo) == course.moodleId)
            #expect(cache.moodle.loadEnrolledMoodleCourseIds().contains(course.moodleId))
        }
        let colors = CourseColorStore(files: cache.colors)
        #expect(listed.allSatisfy { colors.hex(for: $0.courseNo, palette: TigerDuckTheme.coursePaletteHexes) == $0.pickedHex })
        let withdrawn = WithdrawnCourseStore(folders: cache.folders, courses: cache.courses).load(semester: semester)
        #expect(!withdrawn.isEmpty && withdrawn.map(\.courseNo) == fixture.withdrawnCourses?.map(\.courseNo))
        for term in try #require(fixture.pastTerms) {
            let code = try #require(AcademicTerm(code: semester)).regular(termsAgo: term.termsAgo).code
            #expect(cache.courses.loadCourses(semester: code).map(\.courseNo) == term.courses.map(\.courseNo))
        }

        let assignments = cache.assignments.loadAssignments(semester: semester)
        #expect(Set(assignments.map(\.assignmentId)) == Set((fixture.assignments ?? []).map(\.id)))
        #expect(Set(assignments.filter(\.isCompleted).map(\.assignmentId)) == Set((fixture.assignments ?? []).filter { $0.completed == true }.map(\.id)))
        let context = MoodleCacheContext(account: Self.studentId, cache: cache.moodle, assignments: cache.assignments, signIn: signIn)
        let onMoodle = (fixture.moodle?.courses ?? []).flatMap { $0.assignments ?? [] }
        #expect(MoodleCourseAssignments.records(in: context).map(\.cmId).sorted() == onMoodle.compactMap(\.cmid).sorted())

        #expect(assignments.allSatisfy { $0.moodleCmId != nil })
        let late = assignments.filter { $0.status() == .submittedLate }.map(\.assignmentId)
        #expect(late == ["900601"])
        let grades = AssignmentGrades.kept(in: context, news: [], semester: semester)
        #expect(assignments.contains { grades.grade(of: $0) != nil })

        let events = cache.assignments.loadCalendarEvents()
        #expect(Set(events.map(\.source)) == [.moodle, .school, .exam])
        #expect(events.filter { $0.source != .moodle }.count == fixture.calendar?.count)

        let bulletins = cache.bulletins.loadBulletinSummaries()
        #expect(bulletins.count == fixture.bulletins?.count)
        #expect(bulletins.allSatisfy { cache.bulletins.loadBulletinDetail(id: $0.id)?.bodyMd?.isEmpty == false })

        let classmates = try #require(fixture.classmates), penPals = try #require(fixture.penPals)
        #expect(folder.classmates.people.map(\.studentId) == classmates.map(\.studentId) + penPals.map(\.studentId))
        #expect(folder.classmates.people.map(\.nickname) == classmates.map { $0.nickname.text(in: .en) } + penPals.map { ($0.nickname ?? $0.name).text(in: .en) })
        #expect(Set(folder.classmates.people.map(\.id)).count == classmates.count + penPals.count)
        for (penPal, shown) in zip(penPals, folder.classmates.people.dropFirst(classmates.count)) {
            let record = try #require(shown.penPal)
            #expect((shown.id, record.pairedAt) == (penPal.id, try #require(DemoTime.date(penPal.pairedAt))))
            #expect(shown.terms.first?.courses.map(\.courseNo) == penPal.courses?.map(\.courseNo))
            #expect((record.colors[semester] ?? [:]).count == (penPal.courses ?? []).count)
            #expect(record.clubs.map(\.id) == (penPal.clubs ?? []).map(\.id))
            #expect(record.mayRead(.classTable) == (penPal.courses != nil && !record.paused))
            #expect(record.mayRead(.clubs) == (penPal.clubs != nil))
            #expect(record.mayRead(.assignments) == (penPal.assignments != nil))
            let assignments = calls.penPalAssignments[penPal.id] ?? []
            #expect(assignments.map(\.title) == (penPal.assignments ?? []).map { $0.title.text(in: .en) })
            #expect(assignments.allSatisfy { $0.semester == semester && $0.dueAt != nil && !$0.done && !$0.description.isEmpty })
        }
        let names = cache.courses.loadCourseCustomNames()
        #expect(names.compactMapValues { $0["en"] } == Dictionary(uniqueKeysWithValues: listed.compactMap { course in
            course.customName.map { (course.courseNo, $0.text(in: .en)) }
        }))
        let kinds = Set(InboxStore(folders: cache.folders).items.compactMap { item -> String? in
            switch item.content {
            case .announcement: "announcement"
            case .assignment: "assignment"
            case .graded: "graded"
            case .termGrade: "termGrade"
            case .penPalRequest: "penPalRequest"
            case .penPalPaired: "penPalPaired"
            }
        })
        #expect(kinds.count == 6, "the notifications page shows every kind: \(kinds)")
        folder.classmates.update(for: signIn) { people in
            for index in people.indices where people[index].penPal != nil {
                people[index].terms = people[index].terms.map { ImportedPerson.Term(semester: "1141", courseNos: $0.courseNos, courses: $0.courses) }
                people[index].penPal?.colors = [:]
                people[index].penPal?.clubs = []
            }
        }
        SchoolTerms.withTerms(byDate: semester) { account.write(fixture, for: signIn) }
        #expect(calls.penPalRequests == fixture.penPalRequests?.requests(in: .en))
        #expect(calls.penPalRequests?.waiting.isEmpty == false)
        let terms = Set(calls.penPalAssignments.values.joined().map(\.semester))
        #expect(terms == [semester])
        for penPal in penPals {
            let stored = try #require(folder.classmates.people.first { $0.id == penPal.id })
            #expect(stored.terms.map(\.semester) == (penPal.courses == nil ? [] : [semester]))
            #expect((stored.penPal?.colors[semester] ?? [:]).count == (penPal.courses ?? []).count)
            #expect(stored.penPal?.clubs.map(\.id) == (penPal.clubs ?? []).map(\.id))
        }
        #expect(calls.subscribedClubs == Self.subscribedClubs)
        #expect(calls.clubs.count == account.fixture?.clubs?.count)
        #expect(ServerKind.allCases.allSatisfy { statuses.status(for: $0) == .ok })
        #expect(calls.library == [Self.studentId])
        #expect(calls.department == "企業管理系")
        #expect(calls.syncTurnedOff == 1)
    }

    @Test("in the demo, a refused refresh leaves every class-table source ok, with no note")
    func aRefusedRefreshLeavesTheSourcesOk() async throws {
        let folder = Folder()
        let session = AccountSession(signIns: SignInSeries())
        let statuses = ServerStatusTracker()
        let demo = Self.account(folder, statuses: statuses)
        let signIn = demo.startSignIn(in: session)
        demo.write(try #require(demo.fixture), for: signIn)
        let refusal = URLError(.notConnectedToInternet).localizedDescription

        for server in ServerKind.classTableSources where server != .backend {
            CourseFetch.record(.failed, for: server, note: refusal, round: signIn, tracker: statuses)
        }
        await withExclusiveRealDefaults {
            statuses.noteBackendReachable(false)
            statuses.noteSyncResult(false)
        }

        #expect(ServerKind.classTableSources.allSatisfy { statuses.status(for: $0) == .ok })
        #expect(ServerKind.classTableSources.allSatisfy { statuses.note(for: $0) == nil })
    }

    @Test("the demo ended at launch leaves none of its server statuses behind")
    func theEndedDemoLeavesNoStatus() throws {
        let folder = Folder()
        let launch = AccountSession(signIns: SignInSeries())
        let statuses = ServerStatusTracker()
        let demo = Self.account(folder, statuses: statuses)
        demo.write(try #require(demo.fixture), for: demo.startSignIn(in: launch))
        #expect(ServerKind.allCases.allSatisfy { statuses.status(for: $0) == .ok })

        SecureStore.$sharedForTesting.withValue(LockablePhoneKeychain()) { demo.resume(in: launch) }

        #expect(!launch.signIns.currentSignIn.isDemo)
        #expect(ServerKind.allCases.allSatisfy { statuses.status(for: $0) == .unknown })
    }

    @Test("signing out ends the demo, and the sign-out's clearing takes the file's data and the kept key with it")
    func signingOutLeavesTheDemo() async throws {
        let folder = Folder()
        let session = AccountSession(signIns: SignInSeries())
        let signIn = session.startDemoSignIn()
        let semester = SchoolTerms.ofClasses
        let demo = Self.account(folder)
        demo.write(try #require(demo.fixture), for: signIn)
        #expect(!folder.cache.courses.loadCourses(semester: semester).isEmpty)

        session.endSignIn()
        let keptDemo = await withExclusiveRealDefaults { () -> Bool in
            Defaults[.demoSignedIn, for: testSignIn] = true
            defer { Defaults.reset(.demoSignedIn) }
            folder.cache.forgetAccount()
            return Defaults[.demoSignedIn]
        }

        #expect(!keptDemo)
        #expect(!session.signIns.currentSignIn.isDemo)
        #expect(folder.cache.courses.loadCourses(semester: semester).isEmpty)
        #expect(folder.cache.assignments.loadAssignments(semester: semester).isEmpty)
        #expect(folder.cache.bulletins.loadBulletinSummaries().isEmpty)
        #expect(folder.cache.moodle.loadMoodleCourseIdMap().isEmpty)
        #expect(folder.cache.moodle.loadEnrolledMoodleCourseIds().isEmpty)
        #expect(ScoreReportFiles(folders: folder.cache.folders).loadScoreReport(studentId: Self.studentId) == nil)
    }

    @Test("a launch behind the lock screen resumes the demo sign-in, its clubs and its pen pals' assignments, and a classmate removed stays removed")
    func aLockedLaunchResumesTheDemo() async throws {
        let folder = Folder()
        let calls = Calls()
        let demo = Self.account(folder, calls: calls)
        let auth = AuthService(
            session: AccountSession(signIns: SignInSeries()), keychainHasCredentials: { false },
            notificationCenter: NotificationCenter(), demo: demo
        )
        #if os(iOS)
        auth.accountNotifications = DeliveredNotificationsStub()
        #endif
        let keychain = LockablePhoneKeychain()
        let locked = AccountSession(signIns: SignInSeries())
        let unlocked = AccountSession(signIns: SignInSeries())

        await withExclusiveRealDefaults { () async -> Void in
            let saved = (Defaults[.ssoLoginTimestamp], Defaults[.ntustCredentialsPresent])
            defer {
                Defaults[.ssoLoginTimestamp, for: testSignIn] = saved.0
                Defaults[.ntustCredentialsPresent, for: testSignIn] = saved.1
            }
            await SecureStore.$sharedForTesting.withValue(keychain) { () async -> Void in
                #expect(await auth.login(studentId: Self.studentId, password: Self.schoolPassword))
            }
        }
        let classmate = try #require(folder.classmates.people.first)
        folder.classmates.delete(classmate.id, for: auth.session.signIns.currentSignIn)
        let penPalId = UUID()
        folder.classmates.update(for: auth.session.signIns.currentSignIn) { people in
            guard let index = people.firstIndex(where: { $0.penPal != nil }) else { return }
            let stored = people[index]
            people[index] = ImportedPerson(
                id: penPalId, studentId: stored.studentId, nickname: "Kept", importedAt: stored.importedAt,
                sharedAt: stored.sharedAt, terms: [ImportedPerson.Term(semester: "1141", courseNos: [], courses: [])],
                placement: stored.placement, penPal: stored.penPal
            )
        }
        calls.clubs = []
        calls.subscribedClubs = []
        calls.penPalAssignments = [:]
        keychain.isLocked = true
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: locked) }
        #expect(calls.clubs.count == demo.fixture?.clubs?.count)
        #expect(calls.subscribedClubs == Self.subscribedClubs)
        #expect(calls.penPalAssignments.values.joined().count == demo.fixture?.penPals?.flatMap { $0.assignments ?? [] }.count)
        let shown = try #require(calls.penPalAssignments[penPalId])
        #expect(shown.count == demo.fixture?.penPals?.first?.assignments?.count)
        #expect(Set(shown.map(\.semester)) == ["1141"], "the assignments follow the term the pen pal is listed in")
        keychain.isLocked = false
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: unlocked) }

        #expect(locked.signIns.currentSignIn.isDemo)
        #expect(unlocked.signIns.currentSignIn.isDemo)
        #expect(folder.cache.courses.loadCourses(semester: SchoolTerms.ofClasses).count == demo.fixture?.courses?.count)
        #expect(!folder.classmates.people.contains { $0.id == classmate.id })
        #expect(folder.classmates.people.filter { $0.penPal != nil }.map(\.studentId) == demo.fixture?.penPals?.map(\.studentId))
        let penPal = try #require(folder.classmates.people.first { $0.id == penPalId })
        #expect(penPal.nickname == "Kept")
        #expect(penPal.terms.first?.courseNos == demo.fixture?.penPals?.first?.courses?.map(\.courseNo))
        #expect(calls.syncTurnedOff == 3)
    }

    @Test("demo credentials kept without the key start the demo once the Keychain reads back")
    func keptCredentialsWithoutTheKeyStartTheDemo() throws {
        let folder = Folder()
        let demo = Self.account(folder)
        let keychain = LockablePhoneKeychain()
        try keychain.setObject(Data(Self.studentId.utf8), forKey: AppConstants.KeychainKeys.studentId)
        try keychain.setObject(Data(Self.schoolPassword.utf8), forKey: AppConstants.KeychainKeys.password)
        let launch = AccountSession(signIns: SignInSeries())

        keychain.isLocked = true
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: launch) }
        #expect(!launch.signIns.currentSignIn.isDemo)

        keychain.isLocked = false
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: launch) }
        #expect(launch.signIns.currentSignIn.isDemo)
        #expect(Defaults[folder.demoSignedIn])
        #expect(folder.cache.courses.loadCourses(semester: SchoolTerms.ofClasses).count == demo.fixture?.courses?.count)
    }

    @Test("the key kept without demo credentials ends the demo and all it kept once the Keychain reads back")
    func theKeyWithoutCredentialsEndsTheDemo() throws {
        let folder = Folder()
        let calls = Calls()
        let demo = Self.account(folder, calls: calls)
        demo.write(try #require(demo.fixture), for: demo.startSignIn(in: AccountSession(signIns: SignInSeries())))
        let scores = ScoreReportFiles(folders: folder.cache.folders)
        #expect(NTUSTScoreService.cachedScoreReport(studentId: Self.studentId, files: scores) != nil)
        let keychain = LockablePhoneKeychain(absentReadsFailWhileLocked: true)
        let launch = AccountSession(signIns: SignInSeries())

        keychain.isLocked = true
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: launch) }
        #expect(launch.signIns.currentSignIn.isDemo)

        keychain.isLocked = false
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: launch) }
        #expect(!launch.signIns.currentSignIn.isDemo)
        #expect(!Defaults[folder.demoSignedIn])
        #expect(calls.courseChanges.last == Data())
        #expect(calls.storedClubsShown == 1)
        #expect(NTUSTScoreService.cachedScoreReport(studentId: Self.studentId, files: scores) == nil)
        #expect(calls.servicesSignedOut == 1)
    }

    @Test("the demo's clubs and the changes made to them stay off what an account stored, which shows again once the demo ends")
    func theDemoLeavesAnAccountsClubsAlone() async throws {
        try await withExclusiveRealDefaults {
            let subscriptions = ClubSubscriptions.shared
            subscriptions.forget()
            defer { subscriptions.forget() }
            let launch = AccountSession(signIns: SignInSeries())
            for id in [41, 93] { subscriptions.subscribe(id, for: launch.signIns.currentSignIn) }
            subscriptions.setIgnored(true, activity: 5120, day: "2099-01-05", for: launch.signIns.currentSignIn)
            let stored = try #require(Defaults[.clubSubscriptions])
            Defaults[.clubSubscriptionsPushPending, for: launch.signIns.currentSignIn] = false
            let folder = Folder()
            var demo = Self.account(folder)
            demo.stores.showSubscribedClubs = DemoStores().showSubscribedClubs
            demo.stores.showStoredClubs = DemoStores().showStoredClubs
            demo.startSignIn(in: AccountSession(signIns: SignInSeries()))
            let keychain = LockablePhoneKeychain(absentReadsFailWhileLocked: true)

            keychain.isLocked = true
            SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: launch) }
            #expect(subscriptions.subscribedIDs == Self.subscribedClubs)
            #expect(subscriptions.ignoredActivities.isEmpty)
            let dropped = try #require(Self.subscribedClubs.last)
            subscriptions.unsubscribe(dropped, for: launch.signIns.currentSignIn)
            subscriptions.subscribe(70, for: launch.signIns.currentSignIn)
            #expect(subscriptions.subscribedIDs == Self.subscribedClubs.dropLast() + [70])
            #expect(Defaults[.clubSubscriptions] == stored)
            #expect(!subscriptions.hasUnsentChanges)

            keychain.isLocked = false
            SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: launch) }
            #expect(!launch.signIns.currentSignIn.isDemo)
            #expect(subscriptions.subscribedIDs == [41, 93])
            #expect(subscriptions.document.ignored.keys.sorted() == [5120])
            #expect(Defaults[.clubSubscriptions] == stored)
        }
    }

    @Test("the demo's clubs carry the school's own ids, so a search finds them by keyword")
    func theDemosClubsAreFoundByKeyword() {
        let clubs = (DemoFixture.bundled?.clubs ?? []).map { $0.card(in: .zh) }
        #expect(Set(clubs.map(\.id)).count == clubs.count)
        #expect(ClubDirectory.matching("gdg", in: clubs, keywords: ClubSearchKeywords.bundled).map(\.name) == ["開源技術開發研究社"])
        #expect(ClubDirectory.matching("資訊工程", in: clubs, keywords: ClubSearchKeywords.bundled).map(\.name) == ["資工系學會"])
    }

    @Test("each step of the demo's end runs while the demo is still marked, so a cut-short end is run again")
    func theMarkOutlastsEveryStep() {
        let folder = Folder()
        let calls = Calls()
        var demo = Self.account(folder, calls: calls)
        var marked: [Bool] = []
        demo.stores.keepCourseChanges = { _, _ in marked.append(Defaults[folder.demoSignedIn]) }
        demo.stores.showStoredClubs = { marked.append(Defaults[folder.demoSignedIn]) }
        demo.stores.dropScores = { _ in marked.append(Defaults[folder.demoSignedIn]) }
        demo.stores.signOutServices = { marked.append(Defaults[folder.demoSignedIn]) }
        demo.startSignIn(in: AccountSession(signIns: SignInSeries()))

        demo.leave(for: testSignIn, afterCurrentDemo: false)

        #expect(marked == [true, true, true, true])
        #expect(!Defaults[folder.demoSignedIn])
    }

    @Test("a demo end cut short after the clubs is finished at the next launch, and a second end changes nothing")
    func aCutShortEndIsFinishedAtTheNextLaunch() throws {
        let folder = Folder()
        let calls = Calls()
        let demo = Self.account(folder, calls: calls)
        demo.write(try #require(demo.fixture), for: demo.startSignIn(in: AccountSession(signIns: SignInSeries())))
        demo.stores.keepCourseChanges(Data(), testSignIn)
        demo.stores.showStoredClubs()
        let scores = ScoreReportFiles(folders: folder.cache.folders)
        let keychain = LockablePhoneKeychain()
        let launch = AccountSession(signIns: SignInSeries())

        SecureStore.$sharedForTesting.withValue(keychain) {
            KeychainManager.saveString(key: AppConstants.KeychainKeys.studentId, value: "B11399001")
            KeychainManager.saveString(key: AppConstants.KeychainKeys.password, value: "an-account")
            demo.resume(in: launch)
        }
        #expect(!Defaults[folder.demoSignedIn])
        #expect(NTUSTScoreService.cachedScoreReport(studentId: Self.studentId, files: scores) == nil)
        #expect(calls.servicesSignedOut == 1)

        demo.leave(for: launch.signIns.currentSignIn, afterCurrentDemo: false)
        #expect(!Defaults[folder.demoSignedIn])
        #expect(NTUSTScoreService.cachedScoreReport(studentId: Self.studentId, files: scores) == nil)
        #expect(calls.storedClubsShown == 3)
    }

    @Test("between two terms the demo's classes are in both, and its course changes in the one whose classes run", arguments: [
        ("1152", "1151", "1142"), ("1142", "114H", "1141"),
    ])
    func bothTermsHoldTheClasses(byDate: String, ofClasses: String, earlier: String) async throws {
        let folder = Folder()
        let calls = Calls()
        let demo = Self.account(folder, calls: calls)
        let fixture = try #require(demo.fixture)
        let signIn = demo.startSignIn(in: AccountSession(signIns: SignInSeries()))

        await withExclusiveRealDefaults {
            let saved = Defaults[.ssoLoginTimestamp]
            defer { Defaults[.ssoLoginTimestamp, for: testSignIn] = saved }
            SchoolTerms.withTerms(byDate: byDate, ofClasses: ofClasses) { demo.enter(for: signIn) }
        }

        let stored = { folder.cache.courses.loadCourses(semester: $0).map(\.courseNo) }
        let listed = try #require(fixture.courses).map(\.courseNo)
        #expect(stored(byDate) == listed)
        #expect(stored(ofClasses) == listed)
        #expect(!stored(earlier).isEmpty && stored(earlier) != listed)
        let people = folder.classmates.people.filter { !$0.terms.isEmpty }
        #expect(people.contains { $0.penPal == nil } && people.contains { $0.penPal != nil })
        #expect(people.allSatisfy { $0.terms.map(\.semester).sorted() == [byDate, ofClasses].sorted() })
        let changes = try JSONDecoder().decode(CourseChangesDTO.self, from: try #require(calls.courseChanges.last))
        #expect(changes.term == ofClasses)
    }

    @Test("the demo timetable is there in either course language, each in its own")
    func theTimetableIsThereInEitherLanguage() throws {
        let folder = Folder()
        let demo = Self.account(folder)
        let semester = SchoolTerms.ofClasses
        demo.write(try #require(demo.fixture), for: Self.demoSignIn())

        let files = CourseFiles(folders: folder.cache.folders)
        let shown = ["zh-Hant", "en"].map {
            files.loadCourses(semester: semester, language: LanguageManager.resolvedCourseApiLanguage(appLanguage: $0))
        }

        let listed = try #require(demo.fixture?.courses)
        #expect(shown[0].map(\.courseName) == listed.map { $0.name.text(in: .zh) })
        #expect(shown[1].map(\.courseName) == listed.map { $0.name.text(in: .en) })
        #expect(shown[0].map(\.courseName) != shown[1].map(\.courseName))
    }

    @Test("signing out of the demo signs out the library it signed in, and the next launch is no demo")
    func signingOutOfTheDemoSignsOutItsLibrary() async {
        let folder = Folder()
        var demo = Self.account(folder)
        demo.stores.signOutServices = DemoStores().signOutServices
        let auth = AuthService(
            session: AccountSession(signIns: SignInSeries()), keychainHasCredentials: { false },
            notificationCenter: NotificationCenter(), endSchoolSession: { _ in }, demo: demo
        )
        #if os(iOS)
        auth.accountNotifications = DeliveredNotificationsStub()
        #endif
        auth.beginSignOutBackgroundTask = { {} }

        let library = await withExclusiveRealDefaults { () async -> String? in
            let saved = (Defaults[.ssoLoginTimestamp], Defaults[.ntustCredentialsPresent])
            defer {
                Defaults[.ssoLoginTimestamp, for: testSignIn] = saved.0
                Defaults[.ntustCredentialsPresent, for: testSignIn] = saved.1
            }
            return await SecureStore.$sharedForTesting.withValue(MemoryKeychain.locked()) { () async -> String? in
                #expect(await auth.login(studentId: Self.studentId, password: Self.schoolPassword))
                LibraryService.saveCredentials(username: Self.studentId, password: Self.libraryPassword)
                await SignOutPlan.school(auth: auth).run(in: AccountStorage(folders: folder.cache.folders))?.value
                return LibraryService.storedUsername
            }
        }

        let launch = AccountSession(signIns: SignInSeries())
        let locked = LockablePhoneKeychain(absentReadsFailWhileLocked: true)
        locked.isLocked = true
        SecureStore.$sharedForTesting.withValue(locked) { auth.deps.demo.resume(in: launch) }

        #expect(library == nil)
        #expect(!auth.session.signIns.currentSignIn.isDemo)
        #expect(!launch.signIns.currentSignIn.isDemo)
    }

    @Test("push registration does not start for the demo account")
    func pushDoesNotStart() async {
        let signIns = SignInSeries()
        signIns.startDemo()
        let push = PushCoordinator(signIns: signIns)

        push.enable()

        #expect(await push.currentSnapshot().isStarted == false)
    }

    @Test("TigerSync stays off for the demo account")
    func tigerSyncStaysOff() {
        let suiteName = "DemoAccountTests.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        defer { suite.removePersistentDomain(forName: suiteName) }
        let key = AccountKey<Bool>("cloudSyncEnabled", default: true, suite: suite)
        let preference = CloudSyncPreference(key: key)
        let signIn = Self.demoSignIn()

        CloudSyncPreference.turnOffForDemo(signIn, key: key)
        #expect(!preference.isEnabled)
        preference.setEnabled(true, for: signIn)
        #expect(!preference.isEnabled)
        preference.setEnabled(true, for: testSignIn)
        #expect(preference.isEnabled)
    }

    @Test("the demo's Moodle notification page reads the file and keeps a switch changed on it")
    func moodleNotificationsFromTheFile() async throws {
        let notifications = try #require(DemoFixture.bundled?.moodle?.notifications)
        let api = MoodleNotificationAPI.demo(notifications.matrix(in: .zh), choices: OSAllocatedUnfairLock(initialState: [:]))
        let matrix = try await api.load()
        #expect(matrix.methods.map(\.id) == ["popup", "email"])
        #expect(matrix.components.map(\.name) == ["作業", "討論區", "測驗卷", "系統"])
        let digest = try #require(matrix.preference("message_provider_mod_forum_digests"))
        #expect(digest.enabled.isEmpty)

        let signIns = SignInSeries()
        signIns.startDemo()
        let ended = signIns.currentSignIn
        signIns.startDemo()
        await #expect(throws: CancellationError.self) { try await api.save(digest.setting("popup", on: true), ended) }
        try await api.save(digest.setting("email", on: true), signIns.currentSignIn)
        #expect(try await api.load().preference(digest.key)?.enabled == ["email"])
        let served = try await MoodleNotificationAPI.serving(Self.demoSignIn(), chinese: false).load()
        #expect(served.components.first?.name == "Assignment")
    }

    @Test("the demo device counts as registered with the backend it never reaches")
    func demoDeviceIsRegistered() {
        let diagnostic = PushDiagnostic(
            isStarted: false, liveActivitiesEnabled: false, notificationAuthStatus: .notDetermined,
            registration: PushRegistrationSnapshot(
                ptsTokenLength: 0, deviceTokenLength: 0, lastError: nil, lastAttemptFoundNoSession: false, lastRegisteredAt: nil
            ),
            resolvedServerURL: URL(string: "https://backend.invalid")!, uuid: "demo"
        )
        #expect(diagnostic.isRegistered(for: Self.demoSignIn()))
        #expect(!diagnostic.isRegistered(for: SignInSeries().currentSignIn))
    }

    @Test("a course page reads the file's Moodle, which needs no network")
    func moodleAnswersFromTheFile() async throws {
        let fixture = try #require(DemoFixture.bundled?.moodle)
        let api = fixture.courses(in: .en).api()
        for course in try #require(fixture.courses) {
            let id = course.moodleId
            let forums = try await api.forums([id])
            #expect(forums.map(\.type) == ["news"] + (course.forums ?? []).map { _ in "general" })
            #expect(try await api.discussions(try #require(forums.first?.id), 0).count == course.announcements?.count)
            for thread in (course.forums ?? []).flatMap({ $0.discussions ?? [] }) {
                #expect(try await api.posts(thread.id).count == thread.posts?.count)
            }
            #expect(try await api.materials(id, nil).sections.count == (course.materials ?? []).count)
            #expect(try await api.members(id).members.count == course.members?.count)
            #expect(try await api.summary(id).names.isEmpty == false)
            let grades = MoodleCourseGrades(items: try await api.gradeItems(id))
            #expect(grades.items.count == (course.grades ?? []).count)
            for assignment in course.assignments ?? [] {
                let submission = try await api.submission(assignment.id)
                #expect(submission.comments == nil, "a submission is answered without its comments")
                #expect(submission.grade?.grade == assignment.submission?.grade?.grade)
                if let cmid = assignment.cmid, let comments = assignment.submission?.comments {
                    #expect(try await api.comments(cmid, try #require(submission.id)).count == comments.count)
                }
            }
            #expect(try await api.groups(id).isEmpty == !(course.assignments ?? []).contains { $0.submission?.group != nil })
        }
        let first = MoodleCourseGrades(items: try await api.gradeItems(90501))
        #expect(first.assignmentGrade(cmId: 950102)?.shownGrade == "91")
        #expect(try #require(first.listed.first { $0.cmid == 950103 }).shownGrade == nil)
        let file = MoodleFile(name: "notes.pdf", size: 1, url: "https://moodle.invalid/notes.pdf", mimeType: nil, modified: nil)
        await #expect(throws: URLError.self) { _ = try await api.download(file, { _ in }) }
    }

    @Test("the demo course shows a section summary, a label and an image label whose image loads offline")
    func demoPageText() async throws {
        let moodle = try #require(DemoFixture.bundled?.moodle?.courses(in: .en))
        let api = moodle.api()
        let sections = try await api.materials(90501, nil).sections

        #expect(sections.contains { $0.summary?.text.isEmpty == false })
        let labels = sections.flatMap(\.materials).compactMap { material in
            if case .text(let text) = material.content { text } else { nil }
        }
        #expect(labels.contains { !$0.text.isEmpty && !$0.hasImage && $0.reportVersion == nil })
        let picture = try #require(labels.first { $0.text.isEmpty && $0.hasImage })
        let markdown = MoodleHTMLText.markdown(fromHTML: picture.html, style: .pageText)
        let image = try #require(markdown.firstMatch(of: /!\[[^\]]*\]\(<([^>]+)>\)/).flatMap { URL(string: String($0.1)) })
        #expect(try await api.inlineImage(image, 200, Self.demoSignIn()).width == 200)
    }

    private nonisolated static var demoFiles: [MoodleFile] {
        (DemoMoodleCourses.bundled?.courses ?? []).flatMap { course in
            let materials = course.materials.sections.flatMap(\.materials).flatMap { material -> [MoodleFile] in
                switch material.content {
                case .file(let file): [file]
                case .folder(let files): files
                case .link, .text: []
                }
            }
            let posts: [MoodleFile] = course.forums.flatMap { $0.posts.values.joined().flatMap(\.attachments) }
            let assignments: [MoodleFile] = course.assignments.flatMap { $0.attachments + ($0.submission?.files ?? []) }
            return [course.announcements.flatMap(\.attachments), posts, assignments, materials].flatMap { $0 }
        }
    }

    @Test("each Moodle file in the demo opens as the file it lists, with its content", arguments: demoFiles)
    func demoMoodleFileOpens(_ file: MoodleFile) async throws {
        let moodle = try #require(DemoMoodleCourses.bundled)
        let content = try #require(moodle.files[file.url])
        let folder = Folder()
        let downloads = MoodleFileDownloads(root: folder.root)
        let location = downloads.location(of: file, owner: .module(1), courseId: 90501, account: Self.studentId)

        let copy = await downloads.download(
            file, to: location, fetch: moodle.api().download, for: Self.demoSignIn()
        )

        #expect(copy?.lastPathComponent == file.name)
        #expect(try copy.map { try Data(contentsOf: $0) } == content)
        #expect(content.count == file.size)
    }

    @Test("the empty-classroom page gets the file's week, and weekends have no rooms")
    func emptyClassroomsFromTheFile() async throws {
        let classrooms = try #require(DemoFixture.bundled?.emptyClassroom)
        let monday = try #require(DemoTime.date("2026-09-14"))
        let saturday = try #require(DemoTime.date("2026-09-19"))
        let usage = classrooms.usage(on: monday, in: .en)

        #expect(usage.rooms.count == 23)
        #expect(usage.rooms.allSatisfy { $0.slots.count == ClassroomUsageParser.periodCount })
        #expect(usage.rooms.contains { $0.slots.contains(.booked) })
        #expect(classrooms.usage(on: saturday, in: .en).rooms.isEmpty)

        let calls = Calls()
        let service = ClassroomUsageService(
            session: URLSession(configuration: .ephemeral), queryURL: ClassroomUsageService.queryURL,
            signIn: { _, _ in
                calls.schoolSignIns += 1
                return false
            }
        )
        let credentials = ClassroomUsageService.Credentials(
            studentId: Self.studentId, password: Self.schoolPassword, signIn: Self.demoSignIn()
        )
        let kept = try await service.usage(on: monday, isToday: false, force: true, credentials: credentials)
        #expect(!kept.usage.rooms.isEmpty)
        #expect(calls.schoolSignIns == 0)
    }

    @Test("the demo library signs in and shows the file's QR code without asking the library")
    func libraryFromTheFile() async throws {
        let keychain = MemoryKeychain.locked()
        let qr = try #require(DemoFixture.bundled?.libraryQr?.content)

        let shown = try await withExclusiveRealDefaults {
            try await SecureStore.$sharedForTesting.withValue(keychain) { () async throws -> String in
                try await LibraryService.login(username: Self.studentId, password: Self.libraryPassword, request: { _, _ in
                    Issue.record("the demo library sign-in reached the library")
                    throw URLError(.notConnectedToInternet)
                })
                return try await LibraryService.generateQRCode()
            }
        }

        #expect(shown == qr)
    }
}
