import Defaults
import Foundation
import Observation

/// A pairing link, read in every form a share code's link is.
nonisolated enum PenPalLink {
    private static let type = "/PENPAL/"
    /// A code the backend never issues, for the demo account to show.
    static let demo = ClassTableShareCode.shareHost + type + String(repeating: "0", count: 26)
    private static let alphabet = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    private static func rest(of text: String) -> Substring? {
        guard let path = ClassTableShareCode.shareHostPath(ClassTableShareCode.address(in: text)), path.hasPrefix(type) else { return nil }
        return ClassTableShareCode.withoutTrailingSlash(path.dropFirst(type.count))
    }

    static func isOne(_ text: String) -> Bool { rest(of: text) != nil }

    /// Nil also for a pairing link whose code is damaged.
    static func code(in text: String) -> String? {
        guard let code = rest(of: text), code.count == 26, code.allSatisfy(alphabet.contains) else { return nil }
        return String(code)
    }
}

nonisolated struct PenPalStudent: Equatable, Sendable {
    let name: String?
    let studentId: String

    var label: String { [name, studentId].compactMap { $0 }.joined(separator: " ") }

    /// The school's name alone: the class table's header holds the name beside the term.
    static func defaultNickname(name: String?, studentId: String?) -> String {
        if let name, !name.isEmpty { return name }
        return studentId ?? ""
    }
}

nonisolated enum PenPalPairingFailure: Equatable, Sendable {
    case refused, codeGone, needsSync, otherSyncOff, already, limit, demo, ownCode, tooManyTries, unreachable
    case suspended, blockedByMe, requestLimit, requestUnavailable, unavailableInDemo

    /// `sync_off` is about the caller, `pen_pal_unavailable` about the other student.
    init(_ error: any Error) {
        self = switch error as? PenPalAPI.Refusal {
        case .codeNotFound, .requestGone: .codeGone
        case .syncOff: .needsSync
        case .penPalUnavailable: .otherSyncOff
        case .alreadyPenPals: .already
        case .penPalLimit: .limit
        case .ownCode: .ownCode
        case .tooManyCodes, .tooManyRequests, .tooManyReports: .tooManyTries
        case .suspended: .suspended
        case .blockedByMe: .blockedByMe
        case .requestLimit: .requestLimit
        case .requestUnavailable: .requestUnavailable
        default: .unreachable
        }
    }
}

@MainActor
struct PenPalPairingWorld {
    var client = PenPalClient()
    var refresh: @MainActor (SignIn) async -> Void = { await PenPalRefresh.shared.refresh(for: $0) }
    var blocked: @MainActor (SignIn) -> PenPalPairingFailure? = Self.whyNoPairing
    var resets = PenPalLinkResets.shared

    /// Why this device may not pair for `signIn` now, or nil when it may.
    static func whyNoPairing(for signIn: SignIn) -> PenPalPairingFailure? {
        if signIn.isDemo { return .demo }
        return Defaults[.cloudSyncEnabled] && Defaults[.syncCourses] ? nil : .needsSync
    }
}

extension PenPalStudent {
    init(_ student: PenPalAPI.Student) {
        self.init(name: student.name, studentId: student.studentId)
    }
}

/// The student who scanned a pairing code or opened its link.
@MainActor
@Observable
final class PenPalRequest {
    enum Step: Equatable {
        case confirm(PenPalStudent)
        /// For a one-time code, whose other student answers at once.
        case waiting(PenPalStudent)
        /// For a link: the request stands and needs no wait.
        case sent
        case paired
        case failed(PenPalPairingFailure)
    }

    private(set) var step: Step?
    private(set) var isBusy = false
    @ObservationIgnored private var asked: (code: String, signIn: SignIn)?
    @ObservationIgnored private var departures = 0
    @ObservationIgnored private let world: PenPalPairingWorld

    init(world: PenPalPairingWorld? = nil) {
        self.world = world ?? PenPalPairingWorld()
    }

    var isIdle: Bool { step == nil && !isBusy }

    func isUnderWay(with code: String) -> Bool {
        if case .failed = step { return false }
        return !isIdle && asked?.code == code
    }

    func opened(_ code: String, for signIn: SignIn) async {
        guard isIdle, signIn.isCurrent else { return }
        asked = (code, signIn)
        if let blocked = world.blocked(signIn) {
            step = .failed(blocked)
            return
        }
        await send { try await self.world.client.look(code, for: signIn) } then: { self.showLooked($0) }
    }

    func invite() async {
        guard case .confirm(let owner) = step, let asked, !isBusy else { return }
        await send {
            let answer = try await self.world.client.ask(asked.code, for: asked.signIn)
            guard answer.persistent == true else { return answer }
            // Asking by a link answers the same whether it paired the two or not. The request is sent
            // either way, so a look that fails takes nothing back.
            return (try? await self.world.client.look(asked.code, for: asked.signIn)) ?? answer
        } then: { self.show($0, owner: owner) }
    }

    private func send<Answer>(_ request: () async throws -> Answer, then: (Answer) -> Void) async {
        guard let asked else { return }
        let departures = departures
        isBusy = true
        let answer: Result<Answer, any Error>
        do { answer = .success(try await request()) } catch { answer = .failure(error) }
        guard departures == self.departures else { return }
        isBusy = false
        guard asked.signIn.isCurrent else { return cancel() }
        switch answer {
        case .success(let answer): then(answer)
        case .failure(let error): step = .failed(PenPalPairingFailure(error))
        }
    }

    func poll() async {
        guard case .waiting(let owner) = step, let asked else { return }
        guard asked.signIn.isCurrent else { return cancel() }
        let departures = departures
        do {
            let state = try await world.client.look(asked.code, for: asked.signIn)
            guard departures == self.departures, asked.signIn.isCurrent else { return }
            show(state, owner: owner)
        } catch let refusal as PenPalAPI.Refusal {
            guard departures == self.departures else { return }
            step = .failed(PenPalPairingFailure(refusal))
        } catch {
            // The backend ends a request it has not been asked about for 10 seconds, and the
            // next read that reaches it says so.
            AppLogger.breadcrumb("pairing request read failed: \(error)", category: "penPals")
        }
    }

    /// Leaving the wait takes the request back, so the other student cannot accept unseen.
    func cancel() {
        if case .waiting = step, let asked, asked.signIn.isCurrent {
            let world = world
            Task {
                do {
                    try await world.client.withdraw(asked.code, for: asked.signIn)
                } catch {
                    AppLogger.breadcrumb("pairing request not withdrawn: \(error)", category: "penPals")
                }
            }
        }
        departures += 1
        isBusy = false
        step = nil
        asked = nil
    }

    /// A link's owner is shown each time, also over a request that stands: asking again tells them again.
    private func showLooked(_ state: PenPalAPI.CodeState) {
        guard state.persistent == true else { return show(state, owner: nil) }
        switch state.status {
        case .waiting, .asked: step = state.student.map { .confirm(PenPalStudent($0)) } ?? .failed(.codeGone)
        case .paired: step = .failed(.already)
        case .gone, .refused: step = .failed(.codeGone)
        }
    }

    private func show(_ state: PenPalAPI.CodeState, owner: PenPalStudent?) {
        switch state.status {
        case .waiting:
            step = state.student.map { .confirm(PenPalStudent($0)) } ?? .failed(.codeGone)
        case .asked where state.persistent == true: step = .sent
        case .asked:
            step = (owner ?? state.student.map(PenPalStudent.init)).map { .waiting($0) } ?? .failed(.codeGone)
        case .paired:
            guard state.penPal != nil, let asked else { return step = .failed(.codeGone) }
            step = .paired
            Task { await world.refresh(asked.signIn) }
        case .refused: step = .failed(.refused)
        case .gone: step = .failed(.codeGone)
        }
    }
}

/// The resets by every model of the link, as a menu can reset it while a page reads it.
@MainActor
final class PenPalLinkResets {
    static let shared = PenPalLinkResets()

    private(set) var count = 0
    private var running = SignInBound<Task<PenPalPairingFailure?, Never>?>(empty: nil)

    var underWay: Task<PenPalPairingFailure?, Never>? { running.value }

    func run(for signIn: SignIn, _ reset: @escaping @MainActor () async -> PenPalPairingFailure?) async -> PenPalPairingFailure? {
        count += 1
        let task = Task { await reset() }
        running.set(task, for: signIn)
        defer { if running.value == task { running = SignInBound(empty: nil) } }
        return await task.value
    }
}
