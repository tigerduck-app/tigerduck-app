#if os(iOS)
import Foundation

nonisolated enum MailCheckOutcome: Equatable, Sendable {
    case skippedBusy, skippedSignedOut, skippedDisabled, skippedAuthFailed
    case baselineReset, noNewMail
    case newMail(Int)
    case authFailed
    case failed(MailClientError)

    var isSuccess: Bool {
        switch self {
        case .authFailed, .failed: false
        default: true
        }
    }
}

actor MailChecker {
    static let shared = MailChecker(
        prefs: MailSettingsStore.shared,
        session: .mail,
        notifier: MailNotifier(center: SystemMailNotificationCenter()),
        openSession: { try await MailAccountManager.shared.openSession() },
        onAuthFailure: { await MailAccountManager.shared.handleAuthFailure(for: $0) },
        cache: .shared,
        seenQueue: .shared,
        notificationsDenied: { await NotificationPermission.isDenied() }
    )

    nonisolated let notifier: MailNotifier
    private let prefs: any MailPreferences
    private let session: AccountSession
    private let openSession: @Sendable () async throws -> any MailClient
    private let onAuthFailure: @Sendable (SignIn) async -> Void
    private let now: @Sendable () -> Date
    private let cache: MailCache?
    private let seenQueue: MailSeenQueue
    private let notificationsDenied: @Sendable () async -> Bool
    private var isRunning = false

    init(
        prefs: any MailPreferences,
        session: AccountSession,
        notifier: MailNotifier,
        openSession: @escaping @Sendable () async throws -> any MailClient,
        onAuthFailure: @escaping @Sendable (SignIn) async -> Void,
        now: @escaping @Sendable () -> Date = { Date() },
        cache: MailCache? = nil,
        seenQueue: MailSeenQueue? = nil,
        notificationsDenied: @escaping @Sendable () async -> Bool = { false }
    ) {
        self.prefs = prefs
        self.session = session
        self.notifier = notifier
        self.openSession = openSession
        self.onAuthFailure = onAuthFailure
        self.now = now
        self.cache = cache
        self.seenQueue = seenQueue ?? MailSeenQueue(prefs: prefs)
        self.notificationsDenied = notificationsDenied
    }

    nonisolated static func wantsBackgroundCheck(of prefs: any MailPreferences) -> Bool {
        prefs.studentID != nil && prefs.notificationsEnabled && !prefs.authFailed
    }

    func check() async -> MailCheckOutcome {
        let signIn = await session.startingSignIn
        guard !isRunning else { return .skippedBusy }
        guard prefs.studentID != nil else { return .skippedSignedOut }
        guard !prefs.authFailed else { return .skippedAuthFailed }
        guard prefs.notificationsEnabled else { return .skippedDisabled }
        isRunning = true
        defer { isRunning = false }
        if await notificationsDenied() { return .skippedDisabled }
        guard signIn.isCurrent else { return .skippedSignedOut }
        let startedAt = now()
        prefs.change(for: signIn) { $0.lastCheckAt = startedAt }
        let outcome = await run(for: signIn)
        guard let outcome, signIn.isCurrent else { return .skippedSignedOut }
        return outcome
    }

    func noteSeenByPage(_ status: MailboxStatusInfo, for signIn: SignIn) {
        guard prefs.studentID != nil else { return }
        MailInboxCursor(prefs: prefs).noteSeen(status, for: signIn)
    }

    private func run(for signIn: SignIn) async -> MailCheckOutcome? {
        let client: any MailClient
        do {
            client = try await openSession()
        } catch MailClientError.authenticationFailed {
            await reportAuthFailure(for: signIn)
            return .authFailed
        } catch {
            return .failed(error as? MailClientError ?? .unreachable)
        }

        let outcome: MailCheckOutcome?
        do {
            let result = try await checkInbox(for: signIn, client: client)
            outcome = result?.outcome
            if let result {
                await prefetchBodies(for: signIn, client: client, uidValidity: result.uidValidity, uids: result.notified)
            }
        } catch MailClientError.authenticationFailed {
            await reportAuthFailure(for: signIn)
            outcome = .authFailed
        } catch {
            outcome = .failed(error as? MailClientError ?? .unreachable)
        }
        await client.logout()
        return outcome
    }

    private func reportAuthFailure(for signIn: SignIn) async {
        guard signIn.isCurrent else { return }
        await onAuthFailure(signIn)
    }

    private struct InboxCheck {
        var outcome: MailCheckOutcome
        var uidValidity: UInt32
        var notified: [UInt32] = []
    }

    private func checkInbox(for signIn: SignIn, client: any MailClient) async throws -> InboxCheck? {
        let cursor = MailInboxCursor(prefs: prefs)
        try await seenQueue.send(using: client, for: signIn, waitsForOthers: false)
        let status = try await client.status(folder: MailConstants.inbox)
        guard signIn.isCurrent else { return nil }
        guard let marker = cursor.marker(for: status) else {
            cursor.reset(to: status, for: signIn)
            return InboxCheck(outcome: .baselineReset, uidValidity: status.uidValidity)
        }
        guard status.uidNext > marker else { return InboxCheck(outcome: .noNewMail, uidValidity: status.uidValidity) }

        // `marker:*` always includes the last message, even when its UID is below marker.
        let marksBeforeReading = seenQueue.waiting(in: MailConstants.inbox, uidValidity: status.uidValidity)
        let answered = try await client.summaries(folder: MailConstants.inbox, fromUID: marker)
        let fetched = seenQueue
            .applied(to: marksBeforeReading.applied(to: answered), folder: MailConstants.inbox, uidValidity: status.uidValidity)
            .filter { $0.uid >= marker }
        let mute = prefs.muteSettings
        let checkedAt = now()
        let passedOver = cursor.passedOver(uidValidity: status.uidValidity)
        let unread = fetched.filter { !$0.isSeen && !$0.isDeleted }.sorted { $0.uid < $1.uid }
        let muted = MailInboxCursor.toPassOver(unread, passedOver: passedOver) {
            mute.mutes($0, arrivedAt: $0.arrivedAt ?? checkedAt)
        }
        let fresh = unread.filter { !muted.contains($0.uid) }
        guard signIn.isCurrent else { return nil }
        guard prefs.notificationsEnabled else { return InboxCheck(outcome: .skippedDisabled, uidValidity: status.uidValidity) }
        let unnotified = await notifier.notify(fresh, uidValidity: status.uidValidity)
        if !signIn.isCurrent || !prefs.notificationsEnabled { await notifier.removeAll() }
        let ceiling = fetched.map(\.uid).max().map { $0 + 1 } ?? status.uidNext
        guard signIn.isCurrent else { return nil }
        let advanced = unnotified.min().map { min($0, ceiling) } ?? ceiling
        cursor.advance(to: advanced, uidValidity: status.uidValidity, passedOver: passedOver.union(muted), for: signIn)
        return InboxCheck(
            outcome: fresh.isEmpty ? .noNewMail : .newMail(fresh.count),
            uidValidity: status.uidValidity,
            notified: fresh.map(\.uid)
        )
    }

    private func prefetchBodies(for signIn: SignIn, client: any MailClient, uidValidity: UInt32, uids: [UInt32]) async {
        guard let cache else { return }
        let wipeCount = cache.wipeCount
        for uid in uids.sorted(by: >).prefix(MailConstants.bodyPrefetchLimit) {
            guard !Task.isCancelled, signIn.isCurrent else { return }
            if cache.loadDetail(folder: MailConstants.inbox, uidValidity: uidValidity, uid: uid) != nil { continue }
            do {
                let detail = try await client.detail(folder: MailConstants.inbox, uid: uid, expectedUIDValidity: uidValidity,
                                                     inlineImages: false)
                guard !Task.isCancelled, signIn.isCurrent else { return }
                cache.saveDetail(detail, folder: MailConstants.inbox, uidValidity: uidValidity, unlessWipedSince: wipeCount)
            } catch let error as MailClientError where MailErrorClass(error).endsTheRun {
                return
            } catch {
                continue
            }
        }
    }
}
#endif
