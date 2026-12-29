import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct RefreshOrderTests {
    @MainActor
    private final class Log {
        var events: [String] = []
    }

    @MainActor
    private final class Backend: SchoolDataBackend {
        let log: Log

        init(log: Log) {
            self.log = log
        }

        func uploadCoursesIfChanged(
            _ request: PushAPI.CourseUploadRequest, semester: String, resend: Bool, addedAt: EditTime?,
            for signIn: SignIn, while wanted: @escaping @MainActor () -> Bool
        ) async throws -> Bool {
            log.events.append("upload")
            return true
        }

        func uploadAssignmentsIfChanged(
            _ request: PushAPI.AssignmentUploadRequest, for signIn: SignIn, while wanted: @escaping @MainActor () -> Bool
        ) async throws -> Bool {
            log.events.append("assignment upload")
            return true
        }

        func uploadDepartmentIfChanged(
            _ name: String, for signIn: SignIn, while wanted: @escaping @MainActor () -> Bool
        ) async throws -> Bool {
            log.events.append("department \(name)")
            return true
        }
    }

    private static func uploader(
        _ target: FirstPullGate, _ log: Log, syncing categories: Set<SyncCategory> = [.courses]
    ) -> SchoolDataUploader {
        SchoolDataUploader(
            target: target, backend: Backend(log: log),
            policy: { SyncPolicy(cloudSyncEnabled: true, switchedOn: categories, pendingChecks: []) }
        )
    }

    private static var course: SDCourse { SDCourse(courseNo: "CS1001301", courseName: "Algorithms") }

    @Test(
        "The class table is uploaded while all courses sync, the assignment list while assignments sync too",
        arguments: [
            ([], []), ([.assignments], []), ([.courses], ["upload"]),
            ([.courses, .assignments], ["assignment upload", "upload"]),
        ] as [(Set<SyncCategory>, [String])]
    )
    func theSwitchesDecideWhatIsUploaded(categories: Set<SyncCategory>, uploads: [String]) async throws {
        let account = AccountSession()
        let target = FirstPullGate()
        let log = Log()
        let uploader = Self.uploader(target, log, syncing: categories)
        target.notePull(account.signIns.currentSignIn)

        uploader.uploadAssignments(PushAPI.AssignmentUploadRequest(assignments: []), for: account.signIns.currentSignIn)
        uploader.uploadCourses([Self.course], semester: "1151", for: account.signIns.currentSignIn)

        try await waitUntil { log.events.count == uploads.count }
        for _ in 0..<50 { await Task.yield() }
        #expect(log.events.sorted() == uploads)
    }

    @Test("The department is uploaded under the class table's switch, and only once the school named one")
    func theDepartmentGoesUnderTheClassTablesSwitch() async throws {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.schoolDepartment]
            defer { Defaults[.schoolDepartment, for: testSignIn] = saved }
            for (name, categories, uploads) in [
                ("資訊工程系", [.courses], ["department 資訊工程系"]), ("資訊工程系", [.assignments], []), (nil, [.courses], []),
            ] as [(String?, Set<SyncCategory>, [String])] {
                Defaults[.schoolDepartment, for: testSignIn] = SchoolDepartment(name: name, checkedAt: Date())
                let account = AccountSession()
                let target = FirstPullGate()
                let log = Log()
                let uploader = Self.uploader(target, log, syncing: categories)
                target.notePull(account.signIns.currentSignIn)

                uploader.uploadDepartment(for: account.signIns.currentSignIn)

                try await waitUntil { log.events.count == uploads.count }
                for _ in 0..<50 { await Task.yield() }
                #expect(log.events == uploads)
            }
        }
    }

    @Test("The class table waits while the check a re-enabled course sync owes has not run", arguments: [true, false])
    func anOwedCheckHoldsTheClassTable(isOwed: Bool) async throws {
        let account = AccountSession()
        let target = FirstPullGate()
        let log = Log()
        let uploader = Self.uploader(target, log)
        uploader.owesCourseCheck = { isOwed }
        target.notePull(account.signIns.currentSignIn)

        uploader.uploadCourses([Self.course], semester: "1151", asRoster: true, resend: true, for: account.signIns.currentSignIn)

        let uploads = isOwed ? [] : ["upload"]
        try await waitUntil { log.events.count == uploads.count }
        for _ in 0..<50 { await Task.yield() }
        #expect(log.events == uploads)
    }

    @Test("A school fetch that finishes before the pull applies and uploads only after the pull and the outbox")
    func aSchoolFetchFinishingFirstUploadsAfterThePull() async throws {
        let account = AccountSession()
        let target = FirstPullGate()
        let log = Log()
        let uploader = Self.uploader(target, log)
        let pull = TestGate()
        let ticket = account.signIns.currentSignIn

        let refresh = Task {
            await RefreshOrder.run(
                pull: {
                    await pull.wait()
                    target.notePull(ticket)
                    log.events.append("pulled")
                },
                pushOutbox: { log.events.append("outbox") },
                fetchSchool: { applyAfter in
                    log.events.append("fetched")
                    #expect(await applyAfter() == .completed)
                    log.events.append("applied")
                    uploader.uploadCourses([Self.course], semester: "1151", for: account.signIns.currentSignIn)
                }
            )
        }
        try await waitUntil { log.events == ["fetched"] }
        for _ in 0..<50 { await Task.yield() }
        #expect(log.events == ["fetched"])

        pull.open()
        await refresh.value
        try await waitUntil { log.events.count == 5 }
        #expect(log.events == ["fetched", "pulled", "outbox", "applied", "upload"])
    }

    @Test("A failed pull lets school data apply but holds its uploads until a later pull")
    func aFailedPullHoldsTheSchoolUploads() async throws {
        let account = AccountSession()
        let target = FirstPullGate()
        let log = Log()
        let uploader = Self.uploader(target, log)

        await RefreshOrder.run(
            pull: { log.events.append("pull failed") },
            pushOutbox: { log.events.append("outbox") },
            fetchSchool: { applyAfter in
                #expect(await applyAfter() == .completed)
                log.events.append("applied")
                uploader.uploadCourses([Self.course], semester: "1151", for: account.signIns.currentSignIn)
            }
        )
        for _ in 0..<50 { await Task.yield() }
        #expect(log.events == ["pull failed", "outbox", "applied"])

        target.notePull(account.signIns.currentSignIn)
        try await waitUntil { log.events.last == "upload" }
        #expect(log.events == ["pull failed", "outbox", "applied", "upload"])
    }

    @Test("A refresh cancelled before its pull ends tells its school fetch to apply nothing")
    func aCancelledRefreshAppliesNothing() async throws {
        let log = Log()
        let pull = TestGate()
        var applies: PullOutcome?

        let refresh = Task {
            await RefreshOrder.run(
                pull: {
                    await pull.wait()
                    log.events.append("pulled")
                },
                pushOutbox: { log.events.append("outbox") },
                fetchSchool: { applyAfter in
                    log.events.append("fetched")
                    applies = await applyAfter()
                }
            )
        }
        try await waitUntil { log.events == ["fetched"] }
        refresh.cancel()
        pull.open()
        await refresh.value

        #expect(applies == .cancelled)
        #expect(log.events == ["fetched", "pulled", "outbox"])
    }

    @Test("A colour edited here and not yet sent survives a pull of an older one, and the push after the pull sends it")
    func anUnsentEditSurvivesAnOlderPull() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let overrideURL = baseURL.appendingPathComponent("sync/courses/client:1151:CS1/override")
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(Self.colourReply.utf8)), for: overrideURL)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let client = PushAPIClient(
            baseURLProvider: { baseURL }, session: URLSession(configuration: config),
            authHeaderProvider: { "Bearer test" }
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RefreshOrderTests-\(UUID().uuidString)", isDirectory: true)
        let coordinator = CloudSyncCoordinator(
            pushCoordinator: PushCoordinator(identity: PushIdentity(uuid: "test-device"), apiClient: client),
            outbox: SyncOutbox(directory: directory), isEnabled: true,
            syncsAssignmentMarks: { true }, syncsCourseOverrides: { _ in true }, account: AccountSession(signIns: testSignIns)
        )
        let sample = await coordinator.pendingCourseOverrides()
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        let olderRows: [[String: Any]] = [
            ["moodle_id": "1151CS1", "color_hex": "#4ECDC4"],
            ["moodle_id": "1151CS2", "color_hex": "#4A90E2"],
        ]
        var taken: [String] = []
        var sentBeforePull = -1

        await RefreshOrder.run(
            pull: {
                sentBeforePull = SettingsAPIStub.requests(for: overrideURL).count
                let held = coordinator.courseOverridesToHold(since: sample).colors
                taken = CourseOverridesReconciler.serverCourseColors(
                    olderRows, courseNos: ["1151CS1": "CS1", "1151CS2": "CS2"], holding: held
                ).map(\.courseNo)
            },
            pushOutbox: { await coordinator.syncTick() },
            fetchSchool: { _ = await $0() }
        )

        #expect(sentBeforePull == 0)
        #expect(taken == ["CS2"])
        let sent = SettingsAPIStub.requests(for: overrideURL)
        #expect(sent.count == 1)
        let body = try #require(sent.first.flatMap(SettingsAPIStub.bodyData(from:)))
        #expect(String(decoding: body, as: UTF8.self).contains("#FF6B6B"))
    }

    private static let colourReply =
        ##"{"id":1,"color_hex":"#FF6B6B","custom_names":{},"ignore_assignments":false,"updated_at":"2026-10-12T00:00:00+00:00","applied":["color_hex","custom_name","ignore_assignments"]}"##

    @Test("the launch's refresh covers the activation that follows it at once, and only that one")
    func launchRefreshCoversOneActivation() {
        let launch = ContinuousClock.now
        func covered(startedAt start: ContinuousClock.Instant?, activations: [Duration]) -> [Bool] {
            var refresh = LaunchRefresh()
            if let start { refresh.started(at: start) }
            return activations.map { refresh.coversActivation(at: launch + $0) }
        }

        #expect(covered(startedAt: nil, activations: [.zero]) == [false])
        #expect(covered(startedAt: launch, activations: [.milliseconds(300), .milliseconds(600)]) == [true, false])
        #expect(covered(startedAt: launch, activations: [.seconds(60)]) == [false])
    }
}
