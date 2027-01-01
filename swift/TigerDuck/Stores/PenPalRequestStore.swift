import Defaults
import Foundation

/// The pen pal requests that wait on either side. The pen pal list names the received ones by id,
/// so they are read only when it names others than the ones held here, or when their page opens.
@MainActor
@Observable
final class PenPalRequestStore: AccountScoped {
    typealias Student = PenPalAPI.Student
    typealias Received = PenPalAPI.Requests.Received
    typealias Sent = PenPalAPI.Requests.Sent
    typealias Report = PenPalAPI.Report
    typealias ReportReason = PenPalAPI.ReportReason

    static let shared = PenPalRequestStore()

    /// Held only while the app runs; nil until read.
    private(set) var requests: PenPalAPI.Requests?
    /// The students an answer, a withdrawal or a report is on its way for, each with the mark of its change.
    private var changes: [String: UUID] = [:]
    var answering: Set<String> { Set(changes.keys) }

    @ObservationIgnored private let client: PenPalClient
    @ObservationIgnored private let demoBlocks: DemoPenPalBlocks
    @ObservationIgnored private let blocked: @MainActor (SignIn) -> PenPalPairingFailure?
    @ObservationIgnored private let refreshPenPals: @MainActor (SignIn) -> Void
    @ObservationIgnored private let noteReceived: @MainActor ([PenPalAPI.Requests.Received], SignIn) -> Void
    /// Raised by each read and each change, so that a read that began before a change is dropped.
    @ObservationIgnored private var turn = 0

    init(
        client: PenPalClient = PenPalClient(),
        demoBlocks: DemoPenPalBlocks = .shared,
        blocked: @escaping @MainActor (SignIn) -> PenPalPairingFailure? = PenPalPairingWorld.whyNoPairing,
        refreshPenPals: @escaping @MainActor (SignIn) -> Void = { SchoolRefresh.penPals(for: $0) },
        noteReceived: @escaping @MainActor ([PenPalAPI.Requests.Received], SignIn) -> Void = { InboxStore.shared.note($0, for: $1) }
    ) {
        self.client = client
        self.demoBlocks = demoBlocks
        self.blocked = blocked
        self.refreshPenPals = refreshPenPals
        self.noteReceived = noteReceived
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.forget()
    }

    func forget() {
        turn += 1
        requests = nil
        changes = [:]
        Defaults.reset(.penPalRequestsWaiting)
    }

    /// Follows a read of the pen pal list, which names the received requests that wait; `ids` is nil
    /// when the list had not changed. A read of the requests that failed is made up for then. One
    /// sent to a student who is among the `penPals` now was accepted.
    func listed(_ ids: [UUID]?, penPals: Set<String> = [], for signIn: SignIn) async {
        guard signIn.isCurrent else { return }
        if let ids {
            keepWaiting(ids, for: signIn)
            // Requests told of before a relaunch are not held here, and none waits any more.
            if ids.isEmpty, requests == nil { noteReceived([], signIn) }
        }
        let held = (requests?.waiting ?? []).map(\.id.uuidString)
        let wasAccepted = requests?.sent.contains { penPals.contains($0.student.studentId) } == true
        if wasAccepted || Set(Defaults[.penPalRequestsWaiting]) != Set(held) { await load(for: signIn) }
    }

    /// Whether the requests were read, or a newer read or change took this one's place.
    @discardableResult
    func load(for signIn: SignIn) async -> Bool {
        guard signIn.isCurrent, !signIn.isDemo else { return false }
        turn += 1
        let turn = turn
        do {
            let answer = try await client.requests(for: signIn)
            guard signIn.isCurrent, turn == self.turn else { return true }
            show(answer, for: signIn)
            return true
        } catch {
            AppLogger.breadcrumb("pen pal requests not read: \(error)", category: "penPals")
            return turn != self.turn
        }
    }

    func show(_ requests: PenPalAPI.Requests, for signIn: SignIn) {
        self.requests = requests
        keepWaiting(requests.waiting.map(\.id), for: signIn)
        noteReceived(requests.received, signIn)
    }

    private func keepWaiting(_ ids: [UUID], for signIn: SignIn) {
        let ids = ids.map(\.uuidString)
        if Defaults[.penPalRequestsWaiting] != ids { Defaults[.penPalRequestsWaiting, for: signIn] = ids }
    }

    enum Asked: Equatable {
        case sent
        /// The other student had asked too, which pairs the two at once.
        case paired
        case failed(PenPalPairingFailure)
    }

    /// Asks the student with `studentId`. The backend does not say whether there is one.
    func ask(studentId: String, for signIn: SignIn) async -> Asked {
        if let blocked = blocked(signIn) { return .failed(blocked) }
        guard changes[studentId] == nil else { return .failed(.unreachable) }
        var asked = Asked.sent
        let failure = await change(studentId, for: signIn, mayChangePenPals: true) {
            if try await client.request(studentId: studentId, for: signIn).penPal != nil { asked = .paired }
        }
        return failure.map { .failed($0) } ?? asked
    }

    func accept(_ request: PenPalAPI.Requests.Received, for signIn: SignIn) async -> PenPalPairingFailure? {
        if signIn.isDemo { return .unavailableInDemo }
        if let blocked = blocked(signIn) { return blocked }
        return await change(request.student.studentId, for: signIn, endsRequest: true, mayChangePenPals: true) {
            _ = try await client.acceptRequest(request.id, for: signIn)
        }
    }

    /// Refuses a request, or clears a withdrawn one.
    func refuse(_ request: PenPalAPI.Requests.Received, blocking: Bool = false, for signIn: SignIn) async -> PenPalPairingFailure? {
        let student = request.student
        let failure = await change(student.studentId, for: signIn, endsRequest: true) {
            try await client.refuseRequest(from: student.studentId, blocking: blocking, for: signIn)
        }
        if blocking, signIn.isDemo { demoBlocks.add(PenPalAPI.Block(studentId: student.studentId, name: student.name), for: signIn) }
        return failure
    }

    func withdraw(_ request: PenPalAPI.Requests.Sent, for signIn: SignIn) async -> PenPalPairingFailure? {
        await change(request.student.studentId, for: signIn, endsRequest: true) {
            try await client.withdrawRequest(to: request.student.studentId, for: signIn)
        }
    }

    /// Why the requests cannot be shown after a read that failed.
    func whyUnread(for signIn: SignIn) -> PenPalPairingFailure { blocked(signIn) ?? .unreachable }

    func report(_ report: PenPalAPI.Report, for signIn: SignIn) async -> PenPalPairingFailure? {
        guard changes[report.studentId] == nil else { return .unreachable }
        return await change(report.studentId, for: signIn, endsRequest: report.block, mayChangePenPals: true) { try await client.report(report, for: signIn) }
    }

    /// Every change is read back, as it can move more than the request it names. A request that was
    /// answered or withdrawn elsewhere is no failure: the lists then show what became of it.
    private func change(
        _ studentId: String, for signIn: SignIn, endsRequest: Bool = false, mayChangePenPals: Bool = false, _ send: () async throws -> Void
    ) async -> PenPalPairingFailure? {
        guard signIn.isCurrent, changes[studentId] == nil else { return nil }
        let mark = UUID()
        changes[studentId] = mark
        defer { if changes[studentId] == mark { changes[studentId] = nil } }
        turn += 1
        do {
            if signIn.isDemo { drop(studentId, for: signIn) } else { try await send() }
        } catch PenPalAPI.Refusal.requestGone, PenPalAPI.Refusal.requestNotFound {
            AppLogger.breadcrumb("the pen pal request was gone", category: "penPals")
        } catch {
            return signIn.isCurrent ? PenPalPairingFailure(error) : nil
        }
        guard signIn.isCurrent, !signIn.isDemo else { return nil }
        if endsRequest { drop(studentId, for: signIn) }
        await load(for: signIn)
        if mayChangePenPals { refreshPenPals(signIn) }
        return nil
    }

    private func drop(_ studentId: String, for signIn: SignIn) {
        guard signIn.isCurrent, var requests else { return }
        requests.received.removeAll { $0.student.studentId == studentId }
        requests.sent.removeAll { $0.student.studentId == studentId }
        show(requests, for: signIn)
    }
}
