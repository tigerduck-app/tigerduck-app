#if os(iOS)
import Foundation

@MainActor
final class MailPageSession {
    private let open: () async throws -> any MailClient
    private var opened: (client: any MailClient, signIn: SignIn)?
    /// The open under way and the sign-in it was started in; a later sign-in opens its own.
    private var opening: (task: Task<any MailClient, Error>, signIn: SignIn)?
    private let idleClose: MailIdleClose
    private var uses = Uses()
    var lostSignIns: Int { uses.lostSignIns }
    // NTUST locks the account and its Wi-Fi after repeated failed sign-ins, so every rejection a
    // use sees, thrown or caught, reaches this.
    private let onAuthFailure: @MainActor (SignIn) -> Void
    private let onLostSignIn: @MainActor () -> Void
    let account: AccountSession
    let seenQueue: MailSeenQueue
    private var signOutListener: MailNotificationListener?

    init(
        idleClose: Duration = .seconds(MailConstants.connectionIdleClose),
        closesWhenIdle: Bool = false,
        open: @escaping () async throws -> any MailClient = { try await MailAccountManager.shared.openSession() },
        onAuthFailure: @escaping @MainActor (SignIn) -> Void = { MailAccountManager.shared.handleAuthFailure(for: $0) },
        onLostSignIn: @escaping @MainActor () -> Void = { MailAccountManager.shared.noteUnansweredLogin() },
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + $0) },
        signOutEvents: NotificationCenter = .default,
        account: AccountSession? = nil,
        seenQueue: MailSeenQueue = .shared
    ) {
        self.account = account ?? MailAccountManager.shared.session
        self.seenQueue = seenQueue
        self.idleClose = MailIdleClose(delay: idleClose, sleep: sleep, afterEveryUse: closesWhenIdle)
        self.open = open
        self.onAuthFailure = onAuthFailure
        self.onLostSignIn = onLostSignIn
        signOutListener = MailNotificationListener(center: signOutEvents, name: MailAccountManager.didSignOut) { [weak self] in self?.invalidateForSignOut() }
    }

    func use<T>(
        for signIn: SignIn? = nil, sendsReadMarks: Bool = true, _ body: (any MailClient) async throws -> T
    ) async throws -> T {
        try await run(for: signIn, sendsReadMarks: sendsReadMarks, body) { _, _ in }
    }

    func use<T: MailCaughtRejection>(
        for signIn: SignIn? = nil, sendsReadMarks: Bool = true, _ body: (any MailClient) async throws -> T
    ) async throws -> T {
        try await run(for: signIn, sendsReadMarks: sendsReadMarks, body) { result, signIn in
            if result.rejectedPassword { reportAuthenticationRejection(for: signIn) }
            if result.lostSignIn { noteLostSignIn() }
        }
    }

    func sendWaitingReadMarks(for signIn: SignIn? = nil) async {
        guard !seenQueue.isEmpty else { return }
        try? await use(for: signIn) { _ in }
    }

    private func run<T>(
        for given: SignIn?, sendsReadMarks: Bool, _ body: (any MailClient) async throws -> T,
        then inspect: (T, SignIn) -> Void
    ) async throws -> T {
        let signIn: SignIn
        if let given { signIn = given } else { signIn = await account.startingSignIn }
        guard signIn.isCurrent else { throw CancellationError() }
        cancelClose()
        uses.inFlight += 1
        let client: any MailClient
        do {
            client = try await resolveClient(for: signIn)
        } catch {
            reportIfAuthenticationRejected(error, for: signIn)
            await endUse()
            throw error
        }
        do {
            if sendsReadMarks { try await seenQueue.send(using: client, for: signIn) }
            let result = try await body(client)
            inspect(result, signIn)
            await endUse()
            return result
        } catch {
            if MailErrorClass(error)?.closesConnection == true { uses.pendingDrop = true }
            reportIfAuthenticationRejected(error, for: signIn)
            await endUse()
            throw error
        }
    }

    private func reportIfAuthenticationRejected(_ error: any Error, for signIn: SignIn) {
        if (error as? MailClientError) == .signInUnanswered { noteLostSignIn() }
        guard (error as? MailClientError) == .authenticationFailed else { return }
        reportAuthenticationRejection(for: signIn)
    }

    private func noteLostSignIn() {
        uses.lostSignIns += 1
        uses.pendingDrop = true
        onLostSignIn()
    }

    private func reportAuthenticationRejection(for signIn: SignIn) {
        uses.pendingDrop = true
        guard signIn.isCurrent else { return }
        onAuthFailure(signIn)
    }

    func releaseSoon() {
        uses.isReleased = true
        if uses.inFlight == 0 { armClose() }
    }

    func close() async {
        idleClose.cancel()
        uses.isReleased = false
        uses.pendingDrop = false
        let current = opened?.client
        opened = nil
        await current?.logout()
    }

    func invalidateForSignOut() {
        idleClose.cancel()
        uses.isReleased = false
        uses.pendingDrop = false
        opening = nil
        dropClient()
    }

    private func dropClient() {
        let stale = opened?.client
        opened = nil
        if let stale { Task { await stale.logout() } }
    }

    private func endUse() async {
        uses.inFlight -= 1
        guard uses.inFlight == 0 else { return }
        if uses.pendingDrop {
            await close()
        } else if uses.isReleased || idleClose.afterEveryUse {
            armClose()
        }
    }

    private func resolveClient(for signIn: SignIn) async throws -> any MailClient {
        if let opened, opened.signIn.isCurrent { return opened.client }
        dropClient()
        if let opening, opening.signIn.isCurrent {
            let client = try await opening.task.value
            guard signIn.isCurrent else { throw CancellationError() }
            return client
        }
        let task = Task { try await open() }
        opening = (task, signIn)
        defer { if opening?.task == task { opening = nil } }
        let client = try await task.value
        guard signIn.isCurrent else {
            await client.logout()
            throw CancellationError()
        }
        opened = (client, signIn)
        return client
    }

    private func cancelClose() {
        idleClose.cancel()
        uses.isReleased = false
    }

    private func armClose() {
        idleClose.arm { [weak self] in await self?.fireClose() }
    }

    private func fireClose() async {
        guard uses.inFlight == 0 else { return }
        await close()
    }

    private struct Uses {
        var inFlight = 0
        var isReleased = false
        var pendingDrop = false
        var lostSignIns = 0
    }
}
#endif
