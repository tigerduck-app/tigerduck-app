import Defaults
import Foundation
import SwiftUI
import Testing
import os
@testable import TigerDuck

@MainActor
struct CloudSyncCoordinatorTests {
    private struct Backend {
        let baseURL = SettingsAPIStub.uniqueBaseURL()

        func url(_ path: String) -> URL { baseURL.appendingPathComponent(path) }

        func requests(_ path: String) -> [URLRequest] { SettingsAPIStub.requests(for: url(path)) }

        func answer(_ path: String, status: Int = 200, body: String = "{}") {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(body.utf8)), for: url(path))
        }
    }

    private static func makeCoordinator(
        _ backend: Backend,
        syncsAssignmentMarks: (@Sendable () -> Bool)? = { true },
        syncsCourseOverrides: @escaping @Sendable (SyncCategory) -> Bool = { _ in true },
        authHeader: @escaping @Sendable () async -> String? = { "Bearer test" }
    ) -> CloudSyncCoordinator {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let client = PushAPIClient(
            baseURLProvider: { [baseURL = backend.baseURL] in baseURL },
            session: URLSession(configuration: config),
            authHeaderProvider: authHeader
        )
        let push = PushCoordinator(identity: PushIdentity(uuid: "test-device"), apiClient: client)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudSyncCoordinatorTests-\(UUID().uuidString)", isDirectory: true)
        guard let syncsAssignmentMarks else {
            return CloudSyncCoordinator(pushCoordinator: push, outbox: SyncOutbox(directory: directory), isEnabled: true,
                                        account: AccountSession(signIns: testSignIns))
        }
        return CloudSyncCoordinator(
            pushCoordinator: push, outbox: SyncOutbox(directory: directory), isEnabled: true,
            syncsAssignmentMarks: syncsAssignmentMarks, syncsCourseOverrides: syncsCourseOverrides, account: AccountSession(signIns: testSignIns)
        )
    }

    private static let markReply = #"{"id":1,"local_status":"ignored","local_status_hlc":1,"applied":true}"#

    @Test("A tick with nothing queued sends no request")
    func emptyTickSendsNothing() async {
        let backend = Backend()
        let coordinator = Self.makeCoordinator(backend)

        await coordinator.syncTick()

        #expect(backend.requests("sync/full").isEmpty)
    }

    @Test("A tick sends the queued mark and never fetches /sync/full")
    func tickSendsOnlyTheQueuedMark() async {
        let backend = Backend()
        backend.answer("sync/assignments/42/override", body: Self.markReply)
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")

        await coordinator.syncTick()

        #expect(backend.requests("sync/assignments/42/override").count == 1)
        #expect(backend.requests("sync/full").isEmpty)
        #expect(await coordinator.outbox.pendingCount() == 0)
    }

    @Test("A mark the backend answers 503 stays queued for a later tick")
    func serverErrorKeepsTheMarkQueued() async {
        let backend = Backend()
        for _ in 0...SyncOutbox.maxAttempts {
            backend.answer("sync/assignments/42/override", status: 503)
        }
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")

        for _ in 0...SyncOutbox.maxAttempts { await coordinator.syncTick() }

        #expect(await coordinator.outbox.snapshot().map(\.attempts) == [0])
    }

    @Test("A mark with no session to send it on stays queued without spending an attempt")
    func markWithoutSessionWaits() async {
        let backend = Backend()
        let coordinator = Self.makeCoordinator(backend, authHeader: { nil })
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")

        for _ in 0...SyncOutbox.maxAttempts { await coordinator.syncTick() }

        #expect(backend.requests("sync/assignments/42/override").isEmpty)
        #expect(await coordinator.outbox.snapshot().map(\.attempts) == [0])
    }

    @Test("A mark the backend keeps refusing still counts as pending, so a pull leaves it alone")
    func refusedMarkStaysPending() async {
        let backend = Backend()
        for _ in 0..<SyncOutbox.maxAttempts {
            backend.answer("sync/assignments/42/override", status: 404)
        }
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")

        for _ in 0..<SyncOutbox.maxAttempts { await coordinator.syncTick() }

        #expect(await coordinator.outbox.pendingCount() == 0)
        #expect(await coordinator.pendingAssignmentOverrideIds() == ["42"])
    }

    @Test("Edits queued or parked are still unsent, and an empty outbox holds none")
    func queuedAndParkedEditsAreUnsent() async {
        let backend = Backend()
        for _ in 0..<SyncOutbox.maxAttempts {
            backend.answer("sync/assignments/42/override", status: 404)
        }
        let coordinator = Self.makeCoordinator(backend)
        #expect(await !coordinator.holdsUnsentEdits())

        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")
        #expect(await coordinator.holdsUnsentEdits())

        for _ in 0..<SyncOutbox.maxAttempts { await coordinator.syncTick() }
        #expect(await coordinator.outbox.pendingCount() == 0)
        #expect(await coordinator.holdsUnsentEdits())
    }

    @Test("A course edit still on its way into the outbox is unsent")
    func anEditOnItsWayInIsUnsent() async {
        let coordinator = Self.makeCoordinator(Backend())
        let enqueuing = coordinator.enqueueCourseColorOverride(moodleId: "7", semester: "1142", colorHex: "#FF7A72")

        #expect(await coordinator.holdsUnsentEdits())
        await enqueuing?.value
        #expect(await coordinator.holdsUnsentEdits())
    }

    @Test("Clearing a mark leaves the outbox after one request")
    func clearedMarkIsSentOnce() async {
        let backend = Backend()
        backend.answer("sync/assignments/42/override", body: #"{"local_status":"none","local_status_hlc":1,"applied":true}"#)
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "none")

        for _ in 0..<SyncOutbox.maxAttempts { await coordinator.syncTick() }

        #expect(backend.requests("sync/assignments/42/override").count == 1)
        #expect(await coordinator.outbox.pendingCount() == 0)
        #expect(await coordinator.pendingAssignmentOverrideIds().isEmpty)
    }

    @Test("With the Assignments switch off a queued mark waits, and a queued colour still goes")
    func switchOffHoldsQueuedMarks() async {
        let backend = Backend()
        backend.answer("sync/courses/client:1151:CS1001301/override", body: Self.colourReply)
        backend.answer("sync/assignments/42/override", body: Self.markReply)
        let syncsMarks = OSAllocatedUnfairLock(initialState: false)
        let coordinator = Self.makeCoordinator(backend) { syncsMarks.withLock { $0 } }
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")
        coordinator.enqueueCourseColorOverride(moodleId: "1151CS1001301", semester: "1151", colorHex: "#FF6B6B")
        for _ in 0..<2000 {
            if await coordinator.outbox.pendingCount() == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }

        await coordinator.syncTick()
        #expect(backend.requests("sync/courses/client:1151:CS1001301/override").count == 1)
        #expect(backend.requests("sync/assignments/42/override").isEmpty)
        #expect(await coordinator.outbox.pendingCount() == 1)

        syncsMarks.withLock { $0 = true }
        await coordinator.syncTick()
        #expect(backend.requests("sync/assignments/42/override").count == 1)
        #expect(await coordinator.outbox.pendingCount() == 0)
    }

    @Test("A colour or name edit goes only while its category syncs and its re-enable check is settled")
    func colourAndNameEditsNeedTheirCategory() {
        func sends(on: Set<SyncCategory>, pending: Set<SyncCategory> = []) -> [Bool] {
            let policy = SyncPolicy(cloudSyncEnabled: true, switchedOn: on, pendingChecks: pending)
            return [policy.sendsCourseOverride(.courseColors), policy.sendsCourseOverride(.courseNames)]
        }
        #expect(sends(on: []) == [false, false])
        #expect(sends(on: [.courses, .courseNames]) == [false, true])
        #expect(sends(on: [.courses, .courseColors, .courseNames], pending: [.courseNames]) == [true, false])
    }

    @Test("A colour or name edit waits in the outbox while its re-enable check is pending, and goes once that is settled")
    func colourAndNameEditsWaitForTheirReenableCheck() async {
        let backend = Backend()
        backend.answer("sync/courses/client:1151:CS1/override", body: Self.colourReply)
        backend.answer("sync/courses/client:1151:EE2/override", body: Self.colourReply)
        let pending = OSAllocatedUnfairLock<Set<SyncCategory>>(initialState: [.courseColors])
        let coordinator = Self.makeCoordinator(backend, syncsCourseOverrides: { category in
            !pending.withLock { $0.contains(category) }
        })
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        await coordinator.enqueueCourseNameOverride(
            moodleId: "1151EE2", semester: "1151", customName: "Circuits", locale: "en"
        )?.value

        await coordinator.syncTick()
        #expect(backend.requests("sync/courses/client:1151:CS1/override").isEmpty)
        #expect(backend.requests("sync/courses/client:1151:EE2/override").count == 1)
        #expect(await coordinator.pendingCourseOverrides().colors == ["1151CS1"])

        pending.withLock { $0 = [.courseNames] }
        await coordinator.syncTick()
        #expect(backend.requests("sync/courses/client:1151:CS1/override").count == 1)
        #expect(await coordinator.outbox.pendingCount() == 0)
    }

    @Test("Use Server waits out a colour edit the outbox is already sending, so the pull after it reads that edit")
    func useServerWaitsForTheEditInFlight() async throws {
        let backend = Backend()
        let gate = SettingsAPIStub.ReplyGate()
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data(Self.colourReply.utf8), gate: gate),
            for: backend.url("sync/courses/client:1151:CS1/override")
        )
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        let drain = Task { await coordinator.syncTick() }
        try await waitUntil { !backend.requests("sync/courses/client:1151:CS1/override").isEmpty }

        let answered = OSAllocatedUnfairLock(initialState: false)
        let useServer = Task {
            await coordinator.discardEdits(of: [.courseColors], courseIgnores: false)
            answered.withLock { $0 = true }
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!answered.withLock { $0 })

        gate.open()
        await useServer.value
        await drain.value
        #expect(answered.withLock { $0 })
        #expect(await coordinator.outbox.pendingCount() == 0)
    }

    @Test("Cancelling a drain, as a sign-out does, cancels the request it is sending, and the edit stays queued")
    func cancellingADrainCancelsItsRequest() async throws {
        let backend = Backend()
        let gate = SettingsAPIStub.ReplyGate()
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data(Self.colourReply.utf8), gate: gate),
            for: backend.url("sync/courses/client:1151:CS1/override")
        )
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        let drain = Task { await coordinator.syncTick() }
        try await waitUntil { !backend.requests("sync/courses/client:1151:CS1/override").isEmpty }

        let ended = OSAllocatedUnfairLock(initialState: false)
        let watcher = Task {
            await drain.value
            ended.withLock { $0 = true }
        }
        drain.cancel()
        try await waitUntil(timeout: .seconds(10)) { ended.withLock { $0 } }
        gate.open()
        await watcher.value

        #expect(await coordinator.outbox.snapshot().map(\.attempts) == [0])
    }

    /// The drain asks whether colours sync after it picked the edit on the outbox and before it
    /// sends it, so holding that answer opens the gap Use Server must close.
    @available(iOS 26.0, macOS 26.0, *)
    @Test("Use Server drops a colour edit a drain picked just before it, though its request had not started")
    func useServerDropsAnEditPickedBeforeIt() async throws {
        let backend = Backend()
        backend.answer("sync/courses/client:1151:CS1/override", body: Self.colourReply)
        let picked = OSAllocatedUnfairLock(initialState: false)
        let release = DispatchSemaphore(value: 0)
        let coordinator = Self.makeCoordinator(backend, syncsCourseOverrides: { _ in
            if !picked.withLock({ $0 }) {
                picked.withLock { $0 = true }
                release.wait()
            }
            return true
        })
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        let drain = Task { await coordinator.syncTick() }
        try await waitUntil { picked.withLock { $0 } }

        let useServer = Task.immediate { await coordinator.discardEdits(of: [.courseColors], courseIgnores: false) }
        release.signal()
        await useServer.value
        await drain.value

        #expect(backend.requests("sync/courses/client:1151:CS1/override").isEmpty)
        #expect(await coordinator.outbox.pendingCount() == 0)
    }

    @Test("Signing out cancels the request of a drain it did not start, and returns once it has stopped")
    func signOutCancelsTheRequestInFlight() async throws {
        let backend = Backend()
        let gate = SettingsAPIStub.ReplyGate()
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data(Self.colourReply.utf8), gate: gate),
            for: backend.url("sync/courses/client:1151:CS1/override")
        )
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        let drain = Task { await coordinator.syncTick() }
        try await waitUntil { !backend.requests("sync/courses/client:1151:CS1/override").isEmpty }
        let ended = OSAllocatedUnfairLock(initialState: false)
        let watcher = Task {
            await drain.value
            ended.withLock { $0 = true }
        }

        await coordinator.settleForSignOut()
        try await waitUntil(timeout: .seconds(10)) { ended.withLock { $0 } }
        gate.open()
        await watcher.value

        #expect(await coordinator.outbox.pendingCount() == 0)
    }

    @available(iOS 26.0, macOS 26.0, *)
    @Test("Waiting for the switches ends once the edits a switch going off drops are gone")
    func transitionsAreAwaited() async {
        let coordinator = Self.makeCoordinator(Backend())
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value

        let signOut = Task.immediate { await coordinator.settleForSignOut() }
        await coordinator.awaitTransitions()

        #expect(await coordinator.outbox.pendingCount() == 0)
        await signOut.value
    }

    /// The drain asks whether colours sync for the second edit after it sent the first, so holding
    /// that answer starts the sign-out while the drain is between two requests.
    @available(iOS 26.0, macOS 26.0, *)
    @Test("Signing out stops a drain under way before it sends its next edit")
    func signOutStopsTheRestOfADrain() async throws {
        let backend = Backend()
        let courses = ["1151CS1", "1151EE2", "1151GE3"]
        for course in courses { backend.answer("sync/courses/\(Self.backendCourseKey(moodleId: course))/override", body: Self.colourReply) }
        let asks = OSAllocatedUnfairLock(initialState: 0)
        let release = DispatchSemaphore(value: 0)
        let coordinator = Self.makeCoordinator(backend, syncsCourseOverrides: { _ in
            if asks.withLock({ $0 += 1; return $0 }) == 2 { release.wait() }
            return true
        })
        for course in courses {
            await coordinator.enqueueCourseColorOverride(moodleId: course, semester: "1151", colorHex: "#FF6B6B")?.value
        }
        let drain = Task { await coordinator.syncTick() }
        try await waitUntil { asks.withLock { $0 } == 2 }

        let signOut = Task.immediate { await coordinator.settleForSignOut() }
        release.signal()
        await signOut.value
        await drain.value

        #expect(courses.map { backend.requests("sync/courses/\(Self.backendCourseKey(moodleId: $0))/override").count } == [1, 0, 0])
    }

    @Test("A colour or name edit counts as pending from the edit until its request is sent")
    func colourAndNameEditsArePendingUntilSent() async {
        let backend = Backend()
        backend.answer("sync/courses/client:1151:CS1/override", body: Self.colourReply)
        backend.answer("sync/courses/client:1151:EE2/override", body: Self.colourReply)
        let coordinator = Self.makeCoordinator(backend)

        coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")
        coordinator.enqueueCourseNameOverride(moodleId: "1151EE2", semester: "1151", customName: "Circuits", locale: "en")
        let pending = await coordinator.pendingCourseOverrides()
        #expect(pending.colors == ["1151CS1"])
        #expect(pending.names == ["1151EE2"])

        for _ in 0..<2000 {
            if await coordinator.outbox.pendingCount() == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let queued = await coordinator.pendingCourseOverrides()
        #expect(queued.colors == ["1151CS1"])
        #expect(queued.names == ["1151EE2"])

        await coordinator.syncTick()

        #expect(backend.requests("sync/courses/client:1151:EE2/override").count == 1)
        let sent = await coordinator.pendingCourseOverrides()
        #expect(sent.colors.isEmpty)
        #expect(sent.names.isEmpty)
    }

    @Test("A colour or name edit queued after a reading is listed after it is sent, and one queued before is not")
    func editsQueuedAfterAReadingAreListedOnceSent() async {
        let backend = Backend()
        for course in ["1151CS0", "1151CS1", "1151EE2"] {
            backend.answer("sync/courses/\(Self.backendCourseKey(moodleId: course))/override", body: Self.colourReply)
        }
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS0", semester: "1151", colorHex: "#4A90E2")?.value

        let reading = await coordinator.pendingCourseOverrides().edits
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        await coordinator.enqueueCourseNameOverride(
            moodleId: "1151EE2", semester: "1151", customName: "Circuits", locale: "en"
        )?.value
        await coordinator.syncTick()

        #expect(backend.requests("sync/courses/client:1151:EE2/override").count == 1)
        let pending = await coordinator.pendingCourseOverrides()
        #expect(pending.colors.isEmpty && pending.names.isEmpty)
        let edited = coordinator.courseOverrides(queuedAfter: reading)
        #expect(edited.colors == ["1151CS1"])
        #expect(edited.names == ["1151EE2"])
    }

    @Test("A full sync holds what its sample listed and what was edited since, sent or not")
    func aFullSyncHoldsWhatItsSampleListedAndWhatWasEditedSince() async {
        let backend = Backend()
        for course in ["1151CS0", "1151CS1", "1151EE2"] {
            backend.answer("sync/courses/\(Self.backendCourseKey(moodleId: course))/override", body: Self.colourReply)
        }
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS0", semester: "1151", colorHex: "#4A90E2")?.value

        let sample = await coordinator.pendingCourseOverrides()
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        await coordinator.enqueueCourseNameOverride(
            moodleId: "1151EE2", semester: "1151", customName: "Circuits", locale: "en"
        )?.value
        await coordinator.syncTick()
        await coordinator.enqueueCourseNameOverride(
            moodleId: "1151EE3", semester: "1151", customName: "Signals", locale: "en"
        )?.value

        #expect(backend.requests("sync/courses/client:1151:CS0/override").count == 1)
        let held = coordinator.courseOverridesToHold(since: sample)
        #expect(held.colors == ["1151CS0", "1151CS1"])
        #expect(held.names == ["1151EE2", "1151EE3"])
    }

    @Test("The task that queues a colour or a name ends once the edit is in the outbox")
    func colourAndNameTasksEndOnceTheEditIsQueued() async {
        let coordinator = Self.makeCoordinator(Backend())

        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        #expect(await coordinator.outbox.pendingCount() == 1)

        await coordinator.enqueueCourseNameOverride(
            moodleId: "1151EE2", semester: "1151", customName: "Circuits", locale: "en"
        )?.value
        #expect(await coordinator.outbox.pendingCount() == 2)
    }

    @Test("A mark after the switch went off mid-drain stays queued")
    func switchTurnedOffMidDrainHoldsTheRest() async {
        let backend = Backend()
        backend.answer("sync/assignments/42/override", body: Self.markReply)
        backend.answer("sync/assignments/43/override", body: Self.markReply)
        let reads = OSAllocatedUnfairLock(initialState: 0)
        let coordinator = Self.makeCoordinator(backend) {
            reads.withLock { count in
                count += 1
                return count == 1
            }
        }
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 43, localStatus: "ignored")

        await coordinator.syncTick()

        #expect(backend.requests("sync/assignments/42/override").count == 1)
        #expect(backend.requests("sync/assignments/43/override").isEmpty)
        #expect(await coordinator.outbox.pendingCount() == 1)
    }

    @Test("A mark goes out with the Assignments switch on and its re-enable check settled")
    func marksGoOutWithTheSwitchOnAndNoCheckPending() {
        func sends(assignments: Bool, pendingChecks: Set<SyncCategory>) -> Bool {
            SyncPolicy(
                cloudSyncEnabled: true, switchedOn: assignments ? [.assignments] : [], pendingChecks: pendingChecks
            ).sendsAssignmentMarks
        }
        #expect(sends(assignments: true, pendingChecks: [.courses]))
        #expect(!sends(assignments: false, pendingChecks: []))
        #expect(!sends(assignments: true, pendingChecks: [.assignments]))
    }

    @Test("After a sign-out the next account's marks and course settings go out, though a re-enable check was pending")
    func signOutLeavesNoCheckHoldingTheNextAccountsEdits() async {
        await withExclusiveRealDefaults {
            let saved = (
                Defaults[.syncAssignments], Defaults[.syncCourses],
                Defaults[.pendingConflictCategories], Defaults[.assignmentMarksSyncedOnce],
                Defaults[.lastSeenCoursesResetAt], Defaults[.categoriesSyncedOnce], Defaults[.courseRowIdsSeen]
            )
            defer {
                Defaults[.syncAssignments] = saved.0
                Defaults[.syncCourses] = saved.1
                Defaults[.pendingConflictCategories, for: testSignIn] = saved.2
                Defaults[.assignmentMarksSyncedOnce, for: testSignIn] = saved.3
                Defaults[.lastSeenCoursesResetAt, for: testSignIn] = saved.4
                Defaults[.categoriesSyncedOnce, for: testSignIn] = saved.5
                Defaults[.courseRowIdsSeen, for: testSignIn] = saved.6
            }
            Defaults[.syncAssignments] = true
            Defaults[.syncCourses] = true
            Defaults[.pendingConflictCategories, for: testSignIn] = [.assignments, .courses]
            Defaults[.assignmentMarksSyncedOnce, for: testSignIn] = true

            SyncProgress.forget()

            #expect(Defaults[.pendingConflictCategories].isEmpty)
            #expect(!Defaults[.assignmentMarksSyncedOnce])
            let backend = Backend()
            backend.answer("sync/assignments/42/override", body: Self.markReply)
            backend.answer("sync/courses/client:1151:CS1001301/override", body: Self.ignoreReply)
            let coordinator = Self.makeCoordinator(backend, syncsAssignmentMarks: nil)
            await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")
            await coordinator.enqueueCourseIgnore(semester: "1151", courseNo: "CS1001301", moodleId: "1151CS1001301",
                                                  moodleCourseId: nil, ignore: true)

            await coordinator.syncTick()

            #expect(backend.requests("sync/assignments/42/override").count == 1)
            #expect(backend.requests("sync/courses/client:1151:CS1001301/override").count == 1)
            #expect(await coordinator.outbox.pendingCount() == 0)
        }
    }

    @Test("Use Server after the re-enable check drops every mark still on its way up, parked too, and no other edit")
    func useServerAfterTheReenableCheckDropsEveryMark() async {
        let backend = Backend()
        for _ in 0..<SyncOutbox.maxAttempts {
            backend.answer("sync/assignments/42/override", status: 404)
        }
        let coordinator = Self.makeCoordinator(backend)
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")
        for _ in 0..<SyncOutbox.maxAttempts { await coordinator.syncTick() }
        #expect(await coordinator.outbox.parkedSnapshot().count == 1)
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 43, localStatus: "none")
        await coordinator.enqueueCourseIgnore(semester: "1151", courseNo: "CS1001301", moodleId: "1151CS1001301",
                                              moodleCourseId: nil, ignore: true)

        await coordinator.discardEdits(of: [.assignments], courseIgnores: false)

        #expect(await coordinator.pendingAssignmentOverrideIds().isEmpty)
        #expect(await coordinator.pendingCourseIgnoreKeys() == ["1151:CS1001301"])
    }

    @Test("Use Server for colours or names drops those edits still queued, and leaves the other kind and every other edit")
    func useServerDropsTheAnsweredColoursOrNames() async {
        let coordinator = Self.makeCoordinator(Backend())
        await coordinator.enqueueCourseColorOverride(moodleId: "1151CS1", semester: "1151", colorHex: "#FF6B6B")?.value
        await coordinator.enqueueCourseNameOverride(
            moodleId: "1151EE2", semester: "1151", customName: "Circuits", locale: "en"
        )?.value
        await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "ignored")
        await coordinator.enqueueCourseIgnore(semester: "1151", courseNo: "CS1001301", moodleId: "1151CS1001301",
                                              moodleCourseId: nil, ignore: true)
        await coordinator.enqueueCourseDelete(semester: "1151", courseNo: "GE3")

        await coordinator.discardEdits(of: [.courses], courseIgnores: true)
        let afterCourses = await coordinator.pendingCourseOverrides()
        #expect(afterCourses.colors == ["1151CS1"])
        #expect(afterCourses.names == ["1151EE2"])

        await coordinator.discardEdits(of: [.courseColors], courseIgnores: true)
        let afterColours = await coordinator.pendingCourseOverrides()
        #expect(afterColours.colors.isEmpty)
        #expect(afterColours.names == ["1151EE2"])

        await coordinator.discardEdits(of: [.courseNames], courseIgnores: true)
        #expect(await coordinator.pendingCourseOverrides().names.isEmpty)
        #expect(await coordinator.pendingAssignmentOverrideIds() == ["42"])
        #expect(await coordinator.pendingCourseIgnoreKeys() == ["1151:CS1001301"])
        #expect(await coordinator.pendingCourseDeleteKeys() == ["1151:GE3"])
    }

    @Test("Use Server for assignments drops the course settings still queued only when its check compared them")
    func useServerDropsCourseSettingsTheCheckCompared() async {
        let coordinator = Self.makeCoordinator(Backend())
        await coordinator.enqueueCourseIgnore(semester: "1151", courseNo: "CS1001301", moodleId: "1151CS1001301",
                                              moodleCourseId: nil, ignore: true)

        await coordinator.discardEdits(of: [.courses, .courseColors, .courseNames], courseIgnores: true)
        #expect(await coordinator.pendingCourseIgnoreKeys() == ["1151:CS1001301"])

        await coordinator.discardEdits(of: [.assignments], courseIgnores: true)
        #expect(await coordinator.pendingCourseIgnoreKeys().isEmpty)
    }

    @Test("Closing the re-enable alert unanswered sends nothing and leaves its categories pending")
    func closingTheReenableAlertUnansweredSendsNothing() async {
        await withExclusiveRealDefaults {
            let saved = (Defaults[.syncAssignments], Defaults[.pendingConflictCategories])
            defer {
                Defaults[.syncAssignments] = saved.0
                Defaults[.pendingConflictCategories, for: testSignIn] = saved.1
            }
            Defaults[.syncAssignments] = true
            Defaults[.pendingConflictCategories, for: testSignIn] = [.assignments, .courseColors]
            let shown = ShownReenableConflict()
            shown.conflict = SyncConflicts.ReenableConflict(
                categories: [.assignments, .courseColors], description: "",
                serverIgnoredCourses: nil, serverMarkedAssignments: ["42"]
            )
            let isPresented = SyncConflicts.reenableAlertIsPresented(
                Binding(get: { shown.conflict }, set: { shown.conflict = $0 })
            )
            let backend = Backend()
            let coordinator = Self.makeCoordinator(backend, syncsAssignmentMarks: nil)
            await coordinator.enqueueAssignmentOverride(moodleCourseId: 0, moodleAssignmentId: 42, localStatus: "none")

            isPresented.wrappedValue = false
            await coordinator.syncTick()

            #expect(!isPresented.wrappedValue)
            #expect(Defaults[.pendingConflictCategories] == [.assignments, .courseColors])
            #expect(backend.requests("sync/assignments/42/override").isEmpty)
            #expect(await coordinator.outbox.pendingCount() == 1)
        }
    }

    private static func backendCourseKey(moodleId: String) -> String {
        "client:\(moodleId.prefix(4)):\(moodleId.dropFirst(4))"
    }

    private static let colourReply =
        ##"{"id":1,"color_hex":"#FF6B6B","custom_names":{},"ignore_assignments":false,"updated_at":"2026-10-12T00:00:00+00:00","applied":["color_hex","custom_name","ignore_assignments"]}"##

    private static let ignoreReply =
        #"{"id":1,"color_hex":null,"custom_names":{},"ignore_assignments":true,"updated_at":"2026-10-13T00:00:00+00:00","applied":["color_hex","custom_name","ignore_assignments"]}"#
}

@MainActor
private final class ShownReenableConflict {
    var conflict: SyncConflicts.ReenableConflict?
}
