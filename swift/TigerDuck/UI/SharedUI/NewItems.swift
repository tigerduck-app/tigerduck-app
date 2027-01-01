import SwiftUI

extension View {
    /// Needs `revealsWhenNew(_:)` on each row. `list` names what `ids` are taken from, such as a
    /// filter, and `isNew` tells an item that arrived from one that was only read later, such as an
    /// older page's.
    func revealsNewItems<ID: Hashable>(
        _ ids: [ID], in list: AnyHashable? = nil, where isNew: @escaping (ID, Set<ID>) -> Bool = { _, _ in true }
    ) -> some View {
        modifier(NewItemScope(shown: .init(ids: ids, list: list), isNew: isNew))
    }

    /// In a List row, apply it to the content the row's `listRow` modifiers wrap: around them, it
    /// hides them from the List.
    func revealsWhenNew(_ id: some Hashable) -> some View {
        modifier(RevealsWhenNew(id: id))
    }
}

@MainActor
final class NewItems<ID: Hashable> {
    struct Shown: Equatable {
        let ids: [ID]
        var list: AnyHashable?
    }

    private var noted: Shown?
    private var lastHeld: Set<ID> = []
    private var arrivals = Arrivals()
    private let now: () -> ContinuousClock.Instant

    init(now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.now = now
    }

    func arrivals(in shown: Shown, where isNew: (ID, Set<ID>) -> Bool) -> Arrivals {
        guard let noted, noted != shown else { return arrivals }
        let wasEmptied = noted.ids.isEmpty && !lastHeld.isEmpty
        guard noted.list == shown.list, wasEmptied || !lastHeld.isDisjoint(with: shown.ids) else { return Arrivals() }
        let joined = Set(shown.ids).subtracting(lastHeld).filter { isNew($0, lastHeld) }
        return joined.isEmpty ? Arrivals() : Arrivals(ids: joined, at: now())
    }

    func note(_ shown: Shown, where isNew: (ID, Set<ID>) -> Bool) {
        arrivals = arrivals(in: shown, where: isNew)
        if !shown.ids.isEmpty || noted?.list != shown.list { lastHeld = Set(shown.ids) }
        noted = shown
    }
}

struct Arrivals: Equatable {
    /// A List makes a new row's cell before or after the update that brought its item ends.
    private static let window = Duration.milliseconds(400)

    var ids: Set<AnyHashable> = []
    var at = ContinuousClock.now

    static func == (lhs: Arrivals, rhs: Arrivals) -> Bool {
        lhs.ids == rhs.ids && (lhs.ids.isEmpty || lhs.at == rhs.at)
    }

    func holds(_ id: AnyHashable, now: ContinuousClock.Instant = .now) -> Bool {
        ids.contains(id) && now - at < Self.window
    }
}

private extension EnvironmentValues {
    @Entry var arrivals = Arrivals()
}

private struct NewItemScope<ID: Hashable>: ViewModifier {
    let shown: NewItems<ID>.Shown
    let isNew: (ID, Set<ID>) -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items = NewItems<ID>()

    func body(content: Content) -> some View {
        let arrivals = items.arrivals(in: shown, where: isNew)
        content
            .environment(\.arrivals, arrivals)
            .transaction(value: shown) { [reduceMotion] in
                if !reduceMotion, !arrivals.ids.isEmpty { $0.animation = .listChange }
            }
            .onChange(of: shown, initial: true) { items.note(shown, where: isNew) }
    }
}

private struct RevealsWhenNew<ID: Hashable>: ViewModifier {
    let id: ID
    @Environment(\.arrivals) private var arrivals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    func body(content: Content) -> some View {
        let isHidden = !hasAppeared && !reduceMotion && arrivals.holds(id)
        content
            .animation(.easeOut(duration: 0.6)) { $0.opacity(isHidden ? 0 : 1) }
            .onAppear { hasAppeared = true }
    }
}
