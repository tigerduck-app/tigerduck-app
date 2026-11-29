import Foundation

nonisolated extension String {
    /// Whether `word` appears in the string, ignoring case and character width, so that a
    /// full-width or upper-case query finds half-width or lower-case text.
    func containsSearchWord(_ word: some StringProtocol) -> Bool {
        range(of: word, options: [.caseInsensitive, .widthInsensitive]) != nil
    }
}

nonisolated extension Array where Element == String {
    /// Whether each word appears in one of the strings.
    func containSearchWords(_ words: [some StringProtocol]) -> Bool {
        words.allSatisfy { word in contains { $0.containsSearchWord(word) } }
    }
}
