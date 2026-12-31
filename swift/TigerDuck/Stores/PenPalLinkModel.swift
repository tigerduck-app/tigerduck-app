import Defaults
import Foundation

/// The student's own pairing link, which stays the same until they reset it. The last one read is
/// shown at once, and with no connection too.
@MainActor
@Observable
final class PenPalLinkModel: AccountScoped, Identifiable {
    private(set) var link: String?
    private(set) var owner: PenPalStudent?
    /// Why there is no link to show.
    private(set) var failure: PenPalPairingFailure?
    private(set) var isResetting = false
    let signIn: SignIn
    @ObservationIgnored private let world: PenPalPairingWorld

    init(signIn: SignIn, studentId: String?, world: PenPalPairingWorld? = nil) {
        self.signIn = signIn
        self.world = world ?? PenPalPairingWorld()
        owner = studentId.map { PenPalStudent(name: nil, studentId: $0) }
        if self.world.blocked(signIn) == nil { showKept() }
    }

    static func forgetAccount(in storage: AccountStorage) {
        Defaults.reset(.penPalLink)
    }

    var mayPair: Bool { world.blocked(signIn) == nil }
    var linkToPaste: String? { link.map(ClassTableShareCode.linkToPaste) }

    func load() async {
        if signIn.isDemo {
            link = PenPalLink.demo
            if let owner { self.owner = PenPalStudent(name: DemoFixture.bundled?.scores?.student?.text(in: .shown), studentId: owner.studentId) }
            return
        }
        if let blocked = world.blocked(signIn) { return fail(blocked) }
        if failure?.mayPassByItself != true { failure = nil }
        if let underWay = world.resets.underWay, await underWay.value == nil, signIn.isCurrent { showKept() }
        let resets = world.resets.count
        do {
            let own = try await world.client.link(for: signIn)
            guard signIn.isCurrent else { return }
            // Read before a reset, it may be the old link.
            guard resets == world.resets.count else { return await load() }
            take(own)
        } catch {
            guard signIn.isCurrent else { return }
            guard resets == world.resets.count else { return await load() }
            let failure = PenPalPairingFailure(error)
            if link == nil || failure != .unreachable { fail(failure) }
        }
    }

    /// Nil once the link is another one.
    func reset() async -> PenPalPairingFailure? {
        guard !isResetting else { return nil }
        if signIn.isDemo { return .unavailableInDemo }
        if let blocked = world.blocked(signIn) { return blocked }
        isResetting = true
        defer { isResetting = false }
        if let underWay = world.resets.underWay {
            let failure = await underWay.value
            if failure == nil, signIn.isCurrent { showKept() }
            return failure
        }
        return await world.resets.run(for: signIn) { [self] in
            do {
                take(try await world.client.resetLink(for: signIn))
                return nil
            } catch {
                return signIn.isCurrent ? PenPalPairingFailure(error) : nil
            }
        }
    }

    private func showKept() {
        if let own = Defaults[.penPalLink].flatMap({ try? JSONDecoder().decode(PenPalAPI.OwnLink.self, from: $0) }) { show(own) }
    }

    private func take(_ own: PenPalAPI.OwnLink) {
        guard signIn.isCurrent else { return }
        failure = nil
        show(own)
        Defaults[.penPalLink, for: signIn] = try? JSONEncoder().encode(own)
    }

    private func show(_ own: PenPalAPI.OwnLink) {
        link = own.link
        owner = PenPalStudent(own.student)
    }

    private func fail(_ failure: PenPalPairingFailure) {
        link = nil
        self.failure = failure
    }
}
