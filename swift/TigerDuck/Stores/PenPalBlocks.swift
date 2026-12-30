import Foundation

/// The students this one has blocked, read when their page opens.
@MainActor
@Observable
final class PenPalBlocks {
    typealias Block = PenPalAPI.Block

    let signIn: SignIn
    /// Nil until read.
    private(set) var blocks: [Block]?
    private(set) var unblocking: Set<String> = []
    private(set) var hasFailed = false

    @ObservationIgnored private let client: PenPalClient

    init(signIn: SignIn, client: PenPalClient = PenPalClient()) {
        self.signIn = signIn
        self.client = client
    }

    func load() async {
        guard !signIn.isDemo else { return blocks = [] }
        do {
            let read = try await client.blocks(for: signIn)
            if signIn.isCurrent { blocks = read }
        } catch {
            hasFailed = true
        }
    }

    func unblock(_ block: Block) async -> PenPalPairingFailure? {
        guard unblocking.insert(block.id).inserted else { return nil }
        defer { unblocking.remove(block.id) }
        do {
            try await client.unblock(block.studentId, for: signIn)
            blocks?.removeAll { $0.id == block.id }
            return nil
        } catch {
            return PenPalPairingFailure(error)
        }
    }
}
