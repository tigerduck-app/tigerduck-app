import Defaults
import Foundation
import os
import Testing
@testable import TigerDuck

/// docs/account-state.md lists what these fill; `tools/check_account_state.py` covers a store
/// added later.
@MainActor
@Suite(.serialized)
struct AccountSwitchTests {
    private static let first = "B11000001"
    private static let second = "B11000002"
    private static let semester = "1141"

    enum Account: CaseIterable {
        case school, library
        #if os(iOS)
        case mail
        #endif
    }

    private struct SavedDefaults {
        private var restores: [() -> Void] = []

        init() {
            keep(.ntustCredentialsPresent)
            keep(.schoolDataSyncedAt)
            keep(.schoolDepartment)
            keep(.classTableSelectedSemester)
            keep(.emptyClassroomBuilding)
            keep(.manualGrades)
            keep(.categoriesSyncedOnce)
            keep(.courseRowIdsSeen)
            keep(.pendingConflictCategories)
            keep(.assignmentMarksSyncedOnce)
            keep(.lastSeenCoursesResetAt)
            keep(.holidayNotifyOverrides)
            keep(.holidayOverridesAwaitingUpload)
            keep(.bulletinsSyncedAt)
            keep(.courseChanges)
            keep(.courseChangesList)
            keep(.courseChangesVersion)
            keep(.scheduleDisplayDocument)
            keep(.scheduleDisplayPushPending)
            keep(.homeLayoutDocument)
            keep(.homeLayoutPushPending)
            keep(.ntustStoredPasswordRefusals)
            keep(.ntustStoredPasswordRefusedAt)
            keep(.ntustStoredPasswordUnansweredAt)
            keep(.libraryStoredPasswordRefusals)
            keep(.libraryStoredPasswordRefusedAt)
            #if os(iOS)
            keep(.browserZoom)
            keep(.browserDesktopSites)
            keep(.browserDataState)
            #endif
        }

        private mutating func keep<Value: Defaults.Serializable>(_ key: Defaults.Key<Value>) {
            let value = Defaults[key]
            restores.append { Defaults[key] = value }
        }

        private mutating func keep<Value: Defaults.Serializable>(_ key: AccountKey<Value>) {
            let value = Defaults[key]
            restores.append { Defaults[key, for: testSignIn] = value }
        }

        @MainActor
        func restore() {
            restores.forEach { $0() }
            ScheduleDisplay.shared.box.reload()
            HomeArrangement.shared.box.reload()
        }
    }

    @MainActor
    private struct Device {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let cache: TestCache
        let keychain = MemoryKeychain.locked()
        #if os(iOS)
        let mailPrefs = InMemoryMailPreferences()
        let mailSecrets = InMemoryMailSecretStorage()
        let mailCache = SchoolMailTestDoubles.temporaryCache()
        #endif

        init() {
            cache = TestCache(
                cacheDir: root.appendingPathComponent("cache", isDirectory: true),
                persistentDir: root.appendingPathComponent("data", isDirectory: true)
            )
        }

        var storage: AccountStorage {
            #if os(iOS)
            AccountStorage(
                folders: cache.folders, mailPreferences: mailPrefs, mailCredentials: MailCredentialStore(storage: mailSecrets)
            )
            #else
            AccountStorage(folders: cache.folders)
            #endif
        }

        #if os(iOS)
        func mailAccount() -> MailAccountManager {
            MailAccountManager(
                prefs: mailPrefs, credentials: MailCredentialStore(storage: mailSecrets), cache: mailCache,
                isDemoLogin: { _, _ in false }, makeClient: { _ in FakeMailClient() }
            )
        }
        #endif

        var files: [String] {
            let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
            return (walk?.allObjects as? [URL] ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .map(\.lastPathComponent)
        }

        func fillSchool() throws {
            cache.courses.saveCourses([], semester: semester, for: testSignIn)
            cache.courses.saveUserAddedCourses([], for: testSignIn)
            cache.courses.saveDeletedCourseNos(["CS1001"], for: testSignIn)
            cache.courses.saveSelectionDroppedNos([semester: ["CS1002"]], for: testSignIn)
            cache.courses.recordRoster(.courseSelection(["CS1003"]), semester: semester, for: testSignIn)
            cache.courses.saveCourseCustomNames([semester: ["CS1001": "Mine"]], for: testSignIn)
            cache.colors.saveCourseColorMap(["CS1001": 0xFF0000])
            cache.colors.savePickedCourseColors(["CS1001"])
            cache.assignments.saveAssignments([], for: testSignIn)
            cache.assignments.apply(.setArchived(id: "1", true), for: testSignIn)
            cache.assignments.apply(.ignoreCourse(courseNo: "CS1001", semester: semester, ignored: true), for: testSignIn)
            cache.assignments.saveCalendarEvents([
                SDCalendarEvent(eventId: "moodle-1", title: "Quiz", date: Date(), source: .moodle),
            ], for: testSignIn)
            cache.bulletins.saveBulletinSummaries([])
            cache.moodle.replaceMoodleCourseIdMap(["1141CS1001": 7], enrolled: [7, 900], for: testSignIn)
            cache.moodle.saveMoodleData(["forum"], fetchedAt: Date(), name: "forums-7", account: first, for: testSignIn)
            try FileManager.default.createDirectory(at: cache.moodleFilesDir, withIntermediateDirectories: true)
            try Data("pdf".utf8).write(to: cache.moodleFilesDir.appendingPathComponent("slides.pdf"))
            try Data("{}".utf8).write(to: cache.persistentDir.appendingPathComponent("imported_class_tables.json"))
            try Data("{}".utf8).write(to: cache.persistentDir.appendingPathComponent("withdrawn_courses.json"))
            try Data(#"["2"]"#.utf8).write(to: cache.persistentDir.appendingPathComponent("locally_completed_assignments.json"))
            Defaults[.schoolDataSyncedAt, for: testSignIn] = Date()
            Defaults[.schoolDepartment, for: testSignIn] = SchoolDepartment(name: "資訊工程系", checkedAt: Date())
            Defaults[.classTableSelectedSemester, for: testSignIn] = semester
            Defaults[.emptyClassroomBuilding, for: testSignIn] = "TR"
            Defaults[.manualGrades, for: testSignIn] = ["1151-CS1001301": "A"]
            Defaults[.categoriesSyncedOnce, for: testSignIn] = [.courses]
            Defaults[.courseRowIdsSeen, for: testSignIn] = [semester: 3]
            Defaults[.pendingConflictCategories, for: testSignIn] = [.courses]
            Defaults[.assignmentMarksSyncedOnce, for: testSignIn] = true
            Defaults[.lastSeenCoursesResetAt, for: testSignIn] = Date()
            Defaults[.holidayNotifyOverrides, for: testSignIn] = [12]
            Defaults[.holidayOverridesAwaitingUpload, for: testSignIn] = [12]
            Defaults[.bulletinsSyncedAt, for: testSignIn] = Date()
            Defaults[.courseChanges, for: testSignIn] = CourseChangesTests.feed([CourseChangesTests.row(1, "cancelled")])
            Defaults[.courseChangesList, for: testSignIn] = "1151|list"
            Defaults[.courseChangesVersion, for: testSignIn] = "version"
            SchoolPasswordPosts.setStoredPasswordRefusals((1, Date()), for: testSignIn)
            #if os(iOS)
            Defaults[.browserZoom, for: testSignIn] = ["moodle2.ntust.edu.tw": 120]
            Defaults[.browserDesktopSites, for: testSignIn] = ["moodle2.ntust.edu.tw"]
            #endif
        }

        func schoolIsEmpty() -> Bool {
            var empty = files.isEmpty && cache.courses.loadDeletedCourseNos().isEmpty && cache.moodle.loadMoodleCourseIdMap().isEmpty
                && cache.moodle.loadEnrolledMoodleCourseIds().isEmpty
                && Defaults[.schoolDataSyncedAt] == nil && Defaults[.classTableSelectedSemester] == nil
                && Defaults[.schoolDepartment] == nil
                && Defaults[.emptyClassroomBuilding] == nil && Defaults[.manualGrades].isEmpty && Defaults[.categoriesSyncedOnce].isEmpty
                && Defaults[.courseRowIdsSeen].isEmpty && Defaults[.pendingConflictCategories].isEmpty
                && !Defaults[.assignmentMarksSyncedOnce] && Defaults[.lastSeenCoursesResetAt] == nil
                && Defaults[.holidayNotifyOverrides].isEmpty && Defaults[.holidayOverridesAwaitingUpload].isEmpty
                && Defaults[.bulletinsSyncedAt] == nil && SchoolPasswordPosts.storedPasswordRefusals.count == 0
                && Defaults[.courseChanges].isEmpty && Defaults[.courseChangesList].isEmpty
                && Defaults[.courseChangesVersion].isEmpty
            #if os(iOS)
            empty = empty && Defaults[.browserZoom].isEmpty && Defaults[.browserDesktopSites].isEmpty
            #endif
            return empty
        }

        func schoolIsKept() -> Bool {
            files.contains("imported_class_tables.json") && files.contains("slides.pdf")
                && cache.courses.loadDeletedCourseNos() == ["CS1001"] && Defaults[.classTableSelectedSemester] == semester
                && Defaults[.holidayNotifyOverrides] == [12] && Defaults[.bulletinsSyncedAt] != nil
                && SchoolPasswordPosts.storedPasswordRefusals.count == 1
        }

        func fillLibrary() {
            KeychainManager.saveString(key: AppConstants.KeychainKeys.libraryUsername, value: "lib-user")
            KeychainManager.saveString(key: AppConstants.KeychainKeys.libraryPassword, value: "lib-password")
            KeychainManager.saveString(key: AppConstants.KeychainKeys.libraryToken, value: "lib-token")
            KeychainManager.saveString(key: AppConstants.KeychainKeys.libraryTokenExpiry, value: "4102444800000")
            LibraryService.setStoredPasswordRefusals((2, Date()), for: testSignIn)
        }

        func libraryIsEmpty() -> Bool {
            LibraryService.storedUsername == nil && LibraryService.storedToken == nil
                && LibraryService.storedPasswordIfAvailable() == nil && LibraryService.storedTokenExpiry == nil
                && LibraryService.storedPasswordRefusals.count == 0
        }

        func libraryIsKept() -> Bool {
            LibraryService.storedUsername == "lib-user" && LibraryService.storedToken == "lib-token"
                && LibraryService.storedPasswordRefusals.count == 2
        }

        #if os(iOS)
        func fillMail() throws {
            mailPrefs.studentID = first
            mailPrefs.inboxNextUID = 4
            try mailSecrets.save("mail-password", forKey: MailCredentialStore.passwordKey)
            mailCache.savePage(MailFolderPage(
                folder: "INBOX", uidValidity: 1, messageCount: 0, summaries: [], oldestLoadedSequence: nil
            ))
        }

        func mailIsEmpty() -> Bool {
            mailPrefs.studentID == nil && mailPrefs.inboxNextUID == nil
                && mailSecrets.load(forKey: MailCredentialStore.passwordKey) == nil
                && mailCache.loadPage(folder: "INBOX") == nil
        }

        func mailIsKept() -> Bool {
            mailPrefs.studentID == first && mailPrefs.inboxNextUID == 4
                && mailSecrets.load(forKey: MailCredentialStore.passwordKey) == "mail-password"
                && mailCache.loadPage(folder: "INBOX") != nil
        }
        #endif
    }

    private static func auth(
        schoolSignIns: OSAllocatedUnfairLock<[String]> = .init(initialState: []),
        moodleToken: OSAllocatedUnfairLock<String?> = .init(initialState: nil)
    ) -> AuthService {
        let auth = AuthService(
            keychainHasCredentials: { false },
            notificationCenter: NotificationCenter(),
            moodleTokens: MoodleTokenService(
                storedCredentials: { nil },
                tokens: .init(
                    load: { moodleToken.withLock { $0 } },
                    save: { triple in moodleToken.withLock { $0 = triple.wstoken } },
                    drop: { moodleToken.withLock { $0 = nil } }
                ),
                harvest: { studentId, _ in .init(signature: "", wstoken: "token-\(studentId)", privatetoken: nil) },
                signIns: SignInSeries()
            ),
            schoolSignIn: { studentId, _, _ in
                schoolSignIns.withLock { $0.append(studentId) }
                return true
            },
            endSchoolSession: { _ in }
        )
        #if os(iOS)
        auth.accountNotifications = DeliveredNotificationsStub([("reminder-1", "assignments")])
        #endif
        auth.beginSignOutBackgroundTask = { {} }
        return auth
    }

    @Test("signing in as a second student after a first leaves nothing of the first")
    func aSecondAccountFindsNothingOfTheFirst() async throws {
        try await withExclusiveRealDefaults {
            let saved = SavedDefaults()
            defer { saved.restore() }
            let device = Device()
            defer { try? FileManager.default.removeItem(at: device.root) }
            let moodleToken = OSAllocatedUnfairLock<String?>(initialState: nil)
            let signedIn = OSAllocatedUnfairLock<[String]>(initialState: [])
            let auth = Self.auth(schoolSignIns: signedIn, moodleToken: moodleToken)
            auth.signOutStoredAccount = { await SignOutPlan.school(auth: auth).run(in: device.storage)?.value }

            try await SecureStore.$sharedForTesting.withValue(device.keychain) {
                #expect(await auth.login(studentId: Self.first, password: "first-password"))
                let firstSignIn = auth.session.signIns.currentSignIn
                try device.fillSchool()
                #expect(device.schoolIsKept())
                #if os(iOS)
                let browserResets = BrowserData.shared.storeResets
                #endif

                #expect(await auth.login(studentId: Self.second, password: "second-password"))
                await auth.ensureBackendSignedIn()

                #expect(signedIn.withLock { $0 } == [Self.first, Self.second])
                #expect(!firstSignIn.isCurrent)
                #expect(auth.storedStudentId == Self.second)
                #expect(auth.storedPassword == "second-password")
                #expect(moodleToken.withLock { $0 } == "token-\(Self.second)")
                #expect(device.schoolIsEmpty())
                #if os(iOS)
                #expect((auth.accountNotifications as? DeliveredNotificationsStub)?.delivered.isEmpty == true)
                // Dropped at the sign-out and again at the sign-in.
                #expect(BrowserData.shared.storeResets >= browserResets + 2)
                #endif
            }
        }
    }

    @Test("display settings and layouts stay through a sign-out for the same student, times and unsent marks included, and go when anyone else signs in, what was set with nobody signed in too")
    func displayChoicesStayForTheSameStudentOnly() async throws {
        try await withExclusiveRealDefaults {
            let saved = SavedDefaults()
            defer { saved.restore() }
            let device = Device()
            defer { try? FileManager.default.removeItem(at: device.root) }
            let auth = Self.auth()
            auth.signOutStoredAccount = { await SignOutPlan.school(auth: auth).run(in: device.storage)?.value }
            ScheduleDisplay.shared.forget()
            HomeArrangement.shared.forget()

            try await SecureStore.$sharedForTesting.withValue(device.keychain) {
                ScheduleDisplay.shared.set(.room, false, for: testSignIn)
                HomeArrangement.shared.setTabs([.home, .calendar], for: testSignIn)

                #expect(await auth.login(studentId: Self.first, password: "first-password"))
                #expect(ScheduleDisplay.shared.isOn(.room))
                #expect(!ScheduleDisplay.shared.box.hasUnsentChanges)
                #expect(HomeArrangement.shared.tabs == AppFeature.defaultTabs)

                ScheduleDisplay.shared.set(.outlineRequired, true, for: testSignIn)
                HomeArrangement.shared.setTabs([.home, .calendar], for: testSignIn)
                let held = ScheduleDisplay.shared.box.document
                await SignOutPlan.school(auth: auth).run(in: device.storage)?.value
                #expect(ScheduleDisplay.shared.box.document == held)

                #expect(await auth.login(studentId: Self.first, password: "first-password"))
                #expect(ScheduleDisplay.shared.box.document == held)
                #expect(ScheduleDisplay.shared.box.hasUnsentChanges)
                #expect(HomeArrangement.shared.tabs == [.home, .calendar])

                #expect(await auth.login(studentId: Self.second, password: "second-password"))
                #expect(ScheduleDisplay.shared.box.document == ScheduleDisplayDocument())
                #expect(!ScheduleDisplay.shared.box.hasUnsentChanges)
                #expect(Defaults[.scheduleDisplayDocument] == nil)
                #expect(HomeArrangement.shared.tabs == AppFeature.defaultTabs)
                #expect(Defaults[.homeLayoutDocument] == nil)

                await SignOutPlan.school(auth: auth).run(in: device.storage)?.value
                #expect(await auth.login(studentId: Self.first, password: "first-password"))
                #expect(!ScheduleDisplay.shared.isOn(.outlineRequired))
            }
        }
    }

    @Test("a sign-in right after a sign-out waits for the calls of the sign-out's last step")
    func aSignInWaitsForTheSignOutsCalls() async throws {
        try await withExclusiveRealDefaults {
            let saved = SavedDefaults()
            defer { saved.restore() }
            let device = Device()
            defer { try? FileManager.default.removeItem(at: device.root) }
            let signedIn = OSAllocatedUnfairLock<[String]>(initialState: [])
            let auth = Self.auth(schoolSignIns: signedIn)
            let (unregistered, unregister) = AsyncStream<Void>.makeStream()
            let callsBegan = OSAllocatedUnfairLock(initialState: false)

            try await SecureStore.$sharedForTesting.withValue(device.keychain) {
                #expect(await auth.login(studentId: Self.first, password: "first-password"))
                SignOutPlan.school(auth: auth, endBackendSession: {
                    {
                        callsBegan.withLock { $0 = true }
                        for await _ in unregistered {}
                    }
                }).run(in: device.storage)

                let signingIn = Task { @MainActor in
                    await SecureStore.$sharedForTesting.withValue(device.keychain) {
                        await auth.login(studentId: Self.second, password: "second-password")
                    }
                }
                try await waitUntil { auth.isLoggingIn && callsBegan.withLock { $0 } }
                try await Task.sleep(for: .milliseconds(100))
                #expect(signedIn.withLock { $0 } == [Self.first])

                unregister.finish()
                #expect(await signingIn.value)
                #expect(signedIn.withLock { $0 } == [Self.first, Self.second])
            }
        }
    }

    @Test("a sign-out empties every store of its account, ones this process never loaded too, and keeps the others'",
          arguments: Account.allCases)
    func aSignOutKeepsTheOtherAccounts(account: Account) async throws {
        try await withExclusiveRealDefaults {
            let saved = SavedDefaults()
            defer { saved.restore() }
            let device = Device()
            defer { try? FileManager.default.removeItem(at: device.root) }
            let auth = Self.auth()

            try await SecureStore.$sharedForTesting.withValue(device.keychain) {
                #expect(await auth.login(studentId: Self.first, password: "first-password"))
                try device.fillSchool()
                device.fillLibrary()
                #if os(iOS)
                try device.fillMail()
                let mail = device.mailAccount()
                #endif

                switch account {
                case .school:
                    await SignOutPlan.school(auth: auth).run(in: device.storage)?.value
                case .library:
                    LibraryService.signOutLibraryOnly()
                #if os(iOS)
                case .mail:
                    mail.logout()
                    await mail.pendingCacheClear?.value
                #endif
                }

                #expect((auth.storedStudentId == nil) == (account == .school))
                #expect(account == .school ? device.schoolIsEmpty() : device.schoolIsKept())
                #expect(account == .library ? device.libraryIsEmpty() : device.libraryIsKept())
                #if os(iOS)
                #expect(account == .mail ? device.mailIsEmpty() : device.mailIsKept())
                #endif
            }
        }
    }
}
