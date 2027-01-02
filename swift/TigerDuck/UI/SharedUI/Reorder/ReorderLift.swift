import CoreGraphics

nonisolated struct ReorderLift: Equatable {
    enum Layout {
        case row
        case column
        /// Its cells must be one size.
        case grid
    }

    let id: String
    let layout: Layout
    private let ids: [String]
    private let slots: [CGRect]
    private let index: Int
    private var targetIndex: Int
    private(set) var offset = CGSize.zero
    private(set) var isLanding = false
    private(set) var isLeaving = false

    var target: String { ids[targetIndex] }

    init?(_ id: String, among ids: [String], frames: [String: CGRect], layout: Layout) {
        let slots = ids.compactMap { frames[$0] }
        guard let index = ids.firstIndex(of: id), slots.count == ids.count else { return nil }
        self.id = id
        self.layout = layout
        self.ids = ids
        self.slots = slots
        self.index = index
        targetIndex = index
    }

    mutating func move(by travel: CGSize, isLeaving: Bool = false) {
        offset = layout == .row ? CGSize(width: withinRow(travel.width), height: Self.give(travel.height)) : travel
        self.isLeaving = isLeaving
        targetIndex = isLeaving ? slots.count - 1 : nearestIndex
    }

    mutating func goBack() {
        isLeaving = false
        targetIndex = index
    }

    mutating func land() {
        isLanding = true
        let slot = slots[index], goal = slots[targetIndex]
        offset = switch layout {
        case .grid: CGSize(width: goal.minX - slot.minX, height: goal.minY - slot.minY)
        case .row: CGSize(width: targetIndex > index ? goal.maxX - slot.maxX : goal.minX - slot.minX, height: 0)
        case .column: CGSize(width: 0, height: targetIndex > index ? goal.maxY - slot.maxY : goal.minY - slot.minY)
        }
    }

    mutating func land(by distance: CGSize) {
        isLanding = true
        offset.width += distance.width
        offset.height += distance.height
    }

    func shift(of neighbour: String) -> CGSize {
        guard let place = ids.firstIndex(of: neighbour), place != index else { return .zero }
        let isPassed = place > index ? place <= targetIndex : place >= targetIndex
        guard isPassed else { return .zero }
        let back = place > index
        switch layout {
        case .grid:
            let from = slots[place], to = slots[back ? place - 1 : place + 1]
            return CGSize(width: to.minX - from.minX, height: to.minY - from.minY)
        case .row:
            let room = slots[index].width + slots[1].minX - slots[0].maxX
            return CGSize(width: back ? -room : room, height: 0)
        case .column:
            let room = slots[index].height + slots[1].minY - slots[0].maxY
            return CGSize(width: 0, height: back ? -room : room)
        }
    }

    private var nearestIndex: Int {
        let x = slots[index].midX + offset.width, y = slots[index].midY + offset.height
        switch layout {
        case .grid:
            return slots.indices.min { hypot(slots[$0].midX - x, slots[$0].midY - y) < hypot(slots[$1].midX - x, slots[$1].midY - y) } ?? index
        case .row:
            return passed(x, start: \.minX, end: \.maxX)
        case .column:
            return passed(y, start: \.minY, end: \.maxY)
        }
    }

    private func passed(_ centre: CGFloat, start: (CGRect) -> CGFloat, end: (CGRect) -> CGFloat) -> Int {
        slots.indices.last { $0 > index && centre > start(slots[$0]) }
            ?? slots.indices.first { $0 < index && centre < end(slots[$0]) }
            ?? index
    }

    private static let give: CGFloat = 16

    private static func give(_ distance: CGFloat) -> CGFloat {
        let pulled = give * (1 - 1 / (abs(distance) * 0.55 / give + 1))
        return distance < 0 ? -pulled : pulled
    }

    private func withinRow(_ distance: CGFloat) -> CGFloat {
        let slack: CGFloat = 8
        let first = slots[0].minX - slots[index].minX - slack
        let last = slots[slots.count - 1].maxX - slots[index].maxX + slack
        return min(max(distance, first), last)
    }
}
