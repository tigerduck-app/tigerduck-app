import Foundation

nonisolated struct ShownClassTablePick {
    private(set) var id: UUID?
    /// A course lookup changes no id or date of the table shown, so its count tells one apart.
    var lookups = 0
    private var previous: UUID??

    mutating func show(_ new: UUID?) {
        if new != id { previous = .some(id) }
        id = new
    }

    mutating func showNext(in rotation: [UUID], after shown: UUID?) {
        let order: [UUID?] = [nil] + rotation
        let index = order.firstIndex(of: shown) ?? 0
        show(order[(index + 1) % order.count])
    }

    mutating func showPrevious(among drawn: [UUID]) -> Bool {
        guard case .some(let previous) = previous, previous.map(drawn.contains) ?? true else { return false }
        show(previous)
        return true
    }
}
