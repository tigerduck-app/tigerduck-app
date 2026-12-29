import Foundation

nonisolated extension String {
    /// Whether `word` appears in the string, ignoring case and character width, so that a
    /// full-width or upper-case query finds half-width or lower-case text.
    func containsSearchWord(_ word: some StringProtocol) -> Bool {
        range(of: word, options: [.caseInsensitive, .widthInsensitive]) != nil
    }

    /// Whether the string has the characters of `word` in their order, whatever stands between them,
    /// as "Google Developer Groups on Campus" has those of "gdgoc".
    func abbreviates(to word: some StringProtocol) -> Bool {
        func folded(_ text: some StringProtocol) -> String { text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil) }
        var rest = folded(self)[...]
        return folded(word).allSatisfy { character in
            guard let found = rest.firstIndex(of: character) else { return false }
            rest = rest[rest.index(after: found)...]
            return true
        }
    }
}

nonisolated extension Array where Element == String {
    func containSearchWords(_ words: [some StringProtocol]) -> Bool {
        words.allSatisfy { word in contains { $0.containsSearchWord(word) } }
    }
}
