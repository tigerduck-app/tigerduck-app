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
    @ObservationIgnored private let demoBlocks: DemoPenPalBlocks

    init(signIn: SignIn, client: PenPalClient = PenPalClient(), demoBlocks: DemoPenPalBlocks = .shared) {
        self.signIn = signIn
        self.client = client
        self.demoBlocks = demoBlocks
    }

    func load() async {
        guard !signIn.isDemo else { return blocks = demoBlocks.blocks }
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
            if signIn.isDemo {
                demoBlocks.remove(block.studentId, for: signIn)
            } else {
                try await client.unblock(block.studentId, for: signIn)
            }
            blocks?.removeAll { $0.id == block.id }
            return nil
        } catch {
            return PenPalPairingFailure(error)
        }
    }
}
