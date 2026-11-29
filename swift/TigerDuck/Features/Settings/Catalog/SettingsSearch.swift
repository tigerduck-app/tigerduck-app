import Foundation

enum SettingsSearch {
    /// The shown rows whose path holds every word of the query, each followed by the items on the
    /// screen it opens that the query is about: an item whose own names (its section and title)
    /// hold every word, or whose path does with a word only its own names hold. A row's name alone
    /// so lists none of its items, and a row whose gate is closed opens no screen, so lists none.
    static func results(for query: String, in state: SettingsState) -> [SettingsSearchResult] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        return SettingsRow.allCases.flatMap { row -> [SettingsSearchResult] in
            guard row.isShown(in: state) else { return [] }
            let path = path(of: row)
            let found = holds(path, words) ? [SettingsSearchResult(row: row, path: path, route: row.route, mark: .row(row))] : []
            guard row.closedReason(in: state) == nil, let screen = row.itemsOn else { return found }
            let route = row.route.last == screen ? row.route : row.route + [screen]
            return found + itemResults(on: screen, of: row, after: path, route: route, words: words, state: state)
        }
    }

    /// The root section the row is under, the page it is on, and its title, with a name the one
    /// before it reads the same as said once, as TigerSync's section and its one row.
    static func path(of row: SettingsRow) -> [String] {
        let place: [LocalizedStringResource] = switch row.place {
        case .section(let section): [section.titleKey]
        case .page(let page): [page.section.titleKey, page.titleKey]
        }
        return said(place.map { String(localized: $0) } + [row.label])
    }

    private static func itemResults(
        on screen: SettingsDestination, of row: SettingsRow, after path: [String], route: [SettingsDestination],
        words: [Substring], state: SettingsState
    ) -> [SettingsSearchResult] {
        screen.items(in: state).flatMap { item -> [SettingsSearchResult] in
            let own = [item.section, item.title].compactMap { $0 }
            let itemPath = said(path + own)
            let narrows = words.contains { !holds(path, [$0]) && holds(own, [$0]) }
            let isFound = itemPath.count > path.count && (holds(own, words) || (holds(itemPath, words) && narrows))
            let found = isFound ? [SettingsSearchResult(row: row, path: itemPath, route: route, mark: item.mark(on: screen))] : []
            guard let next = item.opens else { return found }
            return found + itemResults(on: next, of: row, after: itemPath, route: route + [next], words: words, state: state)
        }
    }

    private static func said(_ names: [String]) -> [String] {
        names.reduce(into: []) { said, name in
            if said.last != name { said.append(name) }
        }
    }

    private static func holds(_ names: [String], _ words: [Substring]) -> Bool {
        words.allSatisfy { word in names.contains { $0.containsSearchWord(word) } }
    }
}
