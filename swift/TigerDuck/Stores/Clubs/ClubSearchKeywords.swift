import Foundation

/// The names a club also goes by, per club id, from `club-search-keywords.json`. That file is
/// edited by hand; its `name` is only for the reader.
nonisolated enum ClubSearchKeywords {
    struct Entry: Decodable {
        let id: Int
        let keywords: [String]
    }

    static let bundled: [Int: [String]] = {
        guard let url = Bundle.main.url(forResource: "club-search-keywords", withExtension: "json"),
              let entries = try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: url)) else { return [:] }
        return Dictionary(entries.map { ($0.id, $0.keywords) }, uniquingKeysWith: +)
    }()
}
