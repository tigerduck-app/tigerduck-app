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

nonisolated struct PairedPenPal: Equatable, Identifiable, Sendable {
    let id: UUID
    let student: PenPalStudent
}

nonisolated enum PenPalPairingFailure: Equatable, Sendable {
    case refused, codeGone, needsSync, otherSyncOff, already, limit, demo, ownCode, tooManyTries, unreachable

    var mayPassByItself: Bool { self == .tooManyTries || self == .unreachable }

    /// `sync_off` is about the caller, `pen_pal_unavailable` about the other student.
    init(_ error: any Error) {
        self = switch error as? PenPalAPI.Refusal {
        case .codeNotFound, .requestGone: .codeGone
        case .syncOff: .needsSync
        case .penPalUnavailable: .otherSyncOff
        case .alreadyPenPals: .already
        case .penPalLimit: .limit
        case .ownCode: .ownCode
        case .tooManyCodes: .tooManyTries
        default: .unreachable
        }
    }
}

@MainActor
struct PenPalPairingWorld {
    var client = PenPalClient()
    var refresh: @MainActor (SignIn) async -> Void = { await PenPalRefresh.shared.refresh(for: $0) }
    var name: @MainActor (PairedPenPal, String, SignIn) async -> Void = { await PenPalRefresh.shared.name($0.id, $1, for: $2) }
    var blocked: @MainActor (SignIn) -> PenPalPairingFailure? = { signIn in
        if signIn.isDemo { return .demo }
        return Defaults[.cloudSyncEnabled] && Defaults[.syncCourses] ? nil : .needsSync
    }
}

private extension PenPalStudent {
    init(_ student: PenPalAPI.Student) {
        self.init(name: student.name, studentId: student.studentId)
    }
}

private extension PairedPenPal {
    init(_ penPal: PenPalAPI.PenPal) {
        self.init(id: penPal.id, student: PenPalStudent(name: penPal.name, studentId: penPal.studentId))
    }
}

/// The student showing a pairing code.
@MainActor
@Observable
final class PenPalCodeModel: Identifiable {
    struct Code: Equatable {
        let id: UUID
        let link: String
        let expiresAt: Date

        var linkToPaste: String { ClassTableShareCode.linkToPaste(link) }
    }

    private(set) var code: Code?
    private(set) var owner: PenPalStudent?
    private(set) var asker: PenPalStudent?
    private(set) var paired: PairedPenPal?
    var failure: PenPalPairingFailure?
    private(set) var isAnswering = false
    let signIn: SignIn
    @ObservationIgnored private let world: PenPalPairingWorld
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var unissued = 0

    var delayBeforeNextPoll: Duration { .seconds(2 << min(unissued, 4)) }

    init(signIn: SignIn, studentId: String?, world: PenPalPairingWorld? = nil) {
        self.signIn = signIn
        self.world = world ?? PenPalPairingWorld()
        owner = studentId.map { PenPalStudent(name: nil, studentId: $0) }
    }

    /// False while this device itself may not pair, as after a visit to the settings that left
    /// TigerSync off.
    var mayPairNow: Bool { world.blocked(signIn) == nil }

    func poll() async {
        guard !isClosed, paired == nil, !isAnswering, failure?.mayPassByItself ?? true else { return }
        if signIn.isDemo {
            if (code?.expiresAt ?? .distantPast) <= AppClock.now() {
                code = Code(id: UUID(), link: PenPalLink.demo, expiresAt: AppClock.now().addingTimeInterval(600))
            }
            return
        }
        // The backend says when a code has run out; the device's clock may be wrong.
        guard let code else { return await issue() }
        do {
            let state = try await world.client.code(code.id, for: signIn)
            guard self.code == code, !isClosed, !isAnswering else { return }
            if state.status != .asked { failure = nil }
            switch state.status {
            case .waiting: asker = nil
            case .asked: asker = state.student.map(PenPalStudent.init)
            case .paired: finish(state.penPal)
            case .gone, .refused: forgetCode()
            }
        } catch PenPalAPI.Refusal.codeNotFound {
            forgetCode()
        } catch {
            // The next turn reads again, and nobody is paired without this student's answer.
            AppLogger.breadcrumb("pairing code read failed: \(error)", category: "penPals")
        }
    }

    func accept() async {
        guard let code, asker != nil, !isAnswering else { return }
        isAnswering = true
        defer { isAnswering = false }
        do {
            let penPal = try await world.client.accept(code.id, for: signIn)
            guard signIn.isCurrent else { return }
            finish(penPal)
        } catch {
            let failure = PenPalPairingFailure(error)
            if !failure.mayPassByItself { asker = nil }
            if isClosed { return await takeBack(code.id) }
            // A request that left spent the code, and the screen shows the next one without a word.
            if failure == .codeGone { self.code = nil } else { self.failure = failure }
        }
    }

    /// The backend refuses a request by ending its code.
    func refuse() async {
        guard let code, !isAnswering else { return }
        forgetCode()
        await takeBack(code.id)
    }

    /// An accept under way still pairs, or takes the code back itself.
    @discardableResult
    func close() -> Task<Void, Never>? {
        isClosed = true
        guard let code, paired == nil, !isAnswering, !signIn.isDemo else { return nil }
        return Task { await takeBack(code.id) }
    }

    private func issue() async {
        forgetCode()
        if let blocked = world.blocked(signIn) {
            failure = blocked
            return
        }
        do {
            let issued = try await world.client.issueCode(for: signIn)
            guard signIn.isCurrent, !isClosed else { return await takeBack(issued.id) }
            code = Code(id: issued.id, link: issued.link, expiresAt: issued.expiresAt)
            failure = nil
            unissued = 0
            guard owner?.name == nil else { return }
            do {
                owner = PenPalStudent(try await world.client.owner(of: issued.code, for: signIn))
            } catch {
                AppLogger.breadcrumb("own name not read: \(error)", category: "penPals")
            }
        } catch {
            failure = PenPalPairingFailure(error)
            unissued += 1
        }
    }

    private func finish(_ penPal: PenPalAPI.PenPal?) {
        asker = nil
        guard let penPal else { return forgetCode() }
        paired = PairedPenPal(penPal)
        Task { await world.refresh(signIn) }
    }

    private func forgetCode() {
        code = nil
        asker = nil
    }

    private func takeBack(_ id: UUID) async {
        do {
            try await world.client.takeBack(id, for: signIn)
        } catch {
            // A code that could not be taken back pairs nobody without an accept and ends in 10 minutes.
            AppLogger.breadcrumb("pairing code not taken back: \(error)", category: "penPals")
        }
    }

    func name(_ nickname: String) async {
        guard let paired else { return }
        await world.name(paired, nickname, signIn)
    }
}

/// The student who scanned a pairing code or opened its link.
@MainActor
@Observable
final class PenPalRequest {
    enum Step: Equatable {
        case confirm(PenPalStudent)
        case waiting(PenPalStudent)
        case paired(PairedPenPal)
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
        await send { try await self.world.client.look(code, for: signIn) } then: { self.show($0, owner: nil) }
    }

    func invite() async {
        guard case .confirm(let owner) = step, let asked, !isBusy else { return }
        await send { try await self.world.client.ask(asked.code, for: asked.signIn) } then: { self.show($0, owner: owner) }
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

    func name(_ nickname: String) async {
        guard case .paired(let paired) = step, let asked else { return }
        step = nil
        self.asked = nil
        await world.name(paired, nickname, asked.signIn)
    }

    private func show(_ state: PenPalAPI.CodeState, owner: PenPalStudent?) {
        switch state.status {
        case .waiting:
            step = state.student.map { .confirm(PenPalStudent($0)) } ?? .failed(.codeGone)
        case .asked:
            step = (owner ?? state.student.map(PenPalStudent.init)).map { .waiting($0) } ?? .failed(.codeGone)
        case .paired:
            guard let penPal = state.penPal, let asked else { return step = .failed(.codeGone) }
            step = .paired(PairedPenPal(penPal))
            Task { await world.refresh(asked.signIn) }
        case .refused: step = .failed(.refused)
        case .gone: step = .failed(.codeGone)
        }
    }
}
