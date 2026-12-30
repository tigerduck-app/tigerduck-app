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
        var penPalAssignments: [PenPalAPI.Assignment] = []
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

        deinit {
            try? FileManager.default.removeItem(at: root)
            UserDefaults().removePersistentDomain(forName: suiteName)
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
            courses: cache.courses, colors: CourseColorStore(files: cache.colors), rounds: AssignmentRounds(),
            classmates: folder.classmates, statuses: statuses, demoSignedIn: folder.demoSignedIn,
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
            showPenPalAssignments: { assignments, _ in calls.penPalAssignments = assignments },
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
            "anchor", "studentId", "department", "school-password", "library-password", "mail", "libraryQr", "courses", "classmates",
            "penPal", "penPalRequests", "assignments", "bulletins", "calendar", "courseChanges", "scores", "clubs", "moodle", "emptyClassroom",
            "informationSystem", "courseEvaluations",
        ])

        let fixture = try #require(DemoFixture.load(from: .main))
        #expect(fixture.courseEvaluations?.courses.count == 3)
        #expect(fixture.courseEvaluations?.questions.count == 9)
        #expect(fixture.studentId == Self.studentId)
        #expect(fixture.schoolPassword == Self.schoolPassword)
        #expect(fixture.libraryPassword == Self.libraryPassword)
        #expect(fixture.courses?.count == 5)
        #expect(fixture.classmates?.count == 1)
        #expect(fixture.assignments?.count == 5)
        #expect(fixture.bulletins?.count == 2)
        #expect(fixture.calendar?.count == 3)
        #expect(fixture.moodle?.courses?.count == 3)
        #expect(fixture.emptyClassroom?.rooms?.isEmpty == false)
        #expect(fixture.informationSystem?.count == 9)
        #expect(fixture.libraryQr?.content.isEmpty == false)
        #if os(iOS)
        let mail = try #require(MailDemoFixture.load(from: .main, in: .en))
        #expect(mail.studentId == Self.studentId)
        #expect(mail.password == Self.schoolPassword)
        #expect(mail.folders.values.map(\.count).reduce(0, +) == 6)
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
        let signIn = account.startSignIn(in: AccountSession(signIns: SignInSeries()))
        let semester = CourseSelectionService.currentSemesterCode()

        await withExclusiveRealDefaults {
            let saved = Defaults[.ssoLoginTimestamp]
            defer { Defaults[.ssoLoginTimestamp, for: testSignIn] = saved }
            account.enter(for: signIn)
        }

        let cache = folder.cache
        let courses = cache.courses.loadCourses(semester: semester)
        #expect(courses.count == 5)
        #expect(courses.first { $0.courseNo == "CS3005301" }?.moodleIdNumber == semester + "CS3005301")
        #expect(CourseColorStore(files: cache.colors).hex(for: "CS3005301", palette: TigerDuckTheme.coursePaletteHexes) == 0xE57373)
        #expect(cache.moodle.lookupMoodleCourseId(idnumber: semester + "CS3005301") == 90501)
        #expect(cache.moodle.loadEnrolledMoodleCourseIds().contains(90501))

        let assignments = cache.assignments.loadAssignments(semester: semester)
        #expect(Set(assignments.map(\.assignmentId)) == ["900001", "900002", "900003", "900004", "900005"])
        #expect(assignments.first { $0.assignmentId == "900003" }?.isCompleted == true)
        let context = MoodleCacheContext(account: Self.studentId, cache: cache.moodle, assignments: cache.assignments, signIn: signIn)
        #expect(MoodleCourseAssignments.records(in: context).map(\.cmId).sorted() == [950001, 950002, 950003, 950004, 950005])

        let events = cache.assignments.loadCalendarEvents()
        #expect(Set(events.map(\.source)) == [.moodle, .semester, .holiday, .exam])
        #expect(events.filter { $0.source != .moodle }.count == 3)

        let bulletins = cache.bulletins.loadBulletinSummaries()
        #expect(bulletins.count == 2)
        #expect(bulletins.allSatisfy { cache.bulletins.loadBulletinDetail(id: $0.id)?.bodyMd?.isEmpty == false })

        #expect(folder.classmates.people.map(\.nickname) == ["Duckling", "Lin Hsiao-Hu"])
        let penPal = try #require(folder.classmates.people.last)
        let allowed = PenPalAPI.Allows(latestClassTable: true, pastClassTables: true, clubs: true, assignments: true)
        #expect((penPal.id, penPal.penPal?.allowsMe, penPal.penPal?.iAllow) == (DemoFixture.PenPal.id, allowed, allowed))
        #expect(penPal.terms.first?.courses.map(\.courseName) == ["Data Structures", "Computer Networks", "Badminton"])
        #expect(penPal.penPal?.colors[semester]?["CS3011301"] == "#F06292")
        #expect(penPal.penPal?.clubs == [PenPalAPI.Clubs.Club(id: 93, color: "#4DD0E1")])
        #expect(ImportedPerson.PenPal.Shared.allCases.allSatisfy { penPal.penPal?.mayRead($0) == true })
        #expect(calls.penPalAssignments.map(\.title) == ["Homework 3: Balanced Binary Trees", "Lab 1: Packet Capture"])
        #expect(calls.penPalAssignments.allSatisfy { $0.semester == semester && $0.dueAt != nil && !$0.done && !$0.description.isEmpty })
        folder.classmates.update(for: signIn) { people in
            for index in people.indices where people[index].penPal != nil {
                people[index].terms = people[index].terms.map { ImportedPerson.Term(semester: "1141", courseNos: $0.courseNos, courses: $0.courses) }
            }
        }
        account.write(try #require(account.fixture), for: signIn)
        #expect(calls.penPalRequests?.received.map(\.student.name) == ["Lee Cheng-En"])
        #expect(calls.penPalRequests?.sent.map(\.student) == [.init(studentId: "B11308977", name: nil)])
        #expect(calls.penPalAssignments.map(\.semester) == ["1141", "1141"], "the assignments follow the term the pen pal is listed in")
        #expect(calls.subscribedClubs == [93, 139])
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
        let semester = CourseSelectionService.currentSemesterCode()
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

    @Test("a launch behind the lock screen resumes the demo sign-in, its clubs and its pen pal's assignments, and a classmate removed stays removed")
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
        calls.clubs = []
        calls.subscribedClubs = []
        calls.penPalAssignments = []
        keychain.isLocked = true
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: locked) }
        #expect(calls.clubs.count == demo.fixture?.clubs?.count)
        #expect(calls.subscribedClubs == [93, 139])
        #expect(calls.penPalAssignments.count == 2)
        keychain.isLocked = false
        SecureStore.$sharedForTesting.withValue(keychain) { demo.resume(in: unlocked) }

        #expect(locked.signIns.currentSignIn.isDemo)
        #expect(unlocked.signIns.currentSignIn.isDemo)
        #expect(folder.cache.courses.loadCourses(semester: CourseSelectionService.currentSemesterCode()).count == 5)
        #expect(folder.classmates.people.map(\.id) == [DemoFixture.PenPal.id])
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
        #expect(folder.cache.courses.loadCourses(semester: CourseSelectionService.currentSemesterCode()).count == 5)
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
            #expect(subscriptions.subscribedIDs == [93, 139])
            #expect(subscriptions.ignoredActivities.isEmpty)
            subscriptions.unsubscribe(139, for: launch.signIns.currentSignIn)
            subscriptions.subscribe(70, for: launch.signIns.currentSignIn)
            #expect(subscriptions.subscribedIDs == [93, 70])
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

    @Test("the demo timetable is there in either course language, each in its own")
    func theTimetableIsThereInEitherLanguage() throws {
        let folder = Folder()
        let demo = Self.account(folder)
        let semester = CourseSelectionService.currentSemesterCode()
        demo.write(try #require(demo.fixture), for: Self.demoSignIn())

        let files = CourseFiles(folders: folder.cache.folders)
        let shown = ["zh-Hant", "en"].map {
            files.loadCourses(semester: semester, language: LanguageManager.resolvedCourseApiLanguage(appLanguage: $0))
        }

        #expect(shown.map(\.count) == [5, 5])
        #expect(shown[0].first { $0.courseNo == "CS3005301" }?.courseName == "資料結構")
        #expect(shown[1].first { $0.courseNo == "CS3005301" }?.courseName == "Data Structures")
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
        let moodle = try #require(DemoFixture.bundled?.moodle?.courses(in: .en))
        let api = moodle.api()
        let course = try #require(moodle.course(90501))

        let forums = try await api.forums([90501])
        #expect(forums.map(\.type) == ["news", "general"])
        #expect(try await api.discussions(course.newsForumId, 0).count == 4)
        let thread = try #require(try await api.discussions(forums[1].id, 0).first)
        #expect(try await !api.posts(thread.id).isEmpty)
        #expect(try await api.materials(90501, nil).sections.count == 3)
        #expect(try await api.members(90501).members.count == 20)
        let grades = MoodleCourseGrades(items: try await api.gradeItems(90501))
        #expect(grades.items.count == 6)
        #expect(grades.assignmentGrade(cmId: 950004)?.shownGrade == "92")
        #expect(grades.assignmentGrade(cmId: 950005)?.shownGrade == "85")
        let pending = try #require(grades.listed.first { $0.cmid == 950001 && $0.itemNumber == 0 })
        #expect(pending.shownGrade == nil)
        #expect(moodle.course(90501)?.assignments.contains { $0.cmid == 950001 } == true)
        #expect(try await api.submission(900004).grade?.grade == "92.00 / 100.00")
        #expect(try await api.summary(90501).names.isEmpty == false)

        let graded = try #require(try await api.submission(900003).id)
        #expect(try await api.submission(900003).comments == nil)
        #expect(try await api.comments(950003, graded).count == 2)
        #expect(try await !api.groups(90502).isEmpty)
        let file = MoodleFile(name: "notes.pdf", size: 1, url: "https://moodle.invalid/notes.pdf", mimeType: nil, modified: nil)
        await #expect(throws: URLError.self) { _ = try await api.download(file, { _ in }) }
    }

    @Test("the demo course shows a section summary, a label and an image label whose image loads offline")
    func demoPageText() async throws {
        let moodle = try #require(DemoFixture.bundled?.moodle?.courses(in: .en))
        let api = moodle.api()
        let sections = try await api.materials(90501, nil).sections

        #expect(sections[1].summary?.text.hasPrefix("Read chapter 1") == true)
        guard case .text(let note) = sections[1].materials.first?.content,
              case .text(let schedule) = sections[2].materials.first?.content else {
            Issue.record("the demo labels decode as text")
            return
        }
        #expect(note.text.contains("9/25 23:59") && note.reportVersion == nil)
        #expect(schedule.text.isEmpty && schedule.hasImage)
        let markdown = MoodleHTMLText.markdown(fromHTML: schedule.html, style: .pageText)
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
