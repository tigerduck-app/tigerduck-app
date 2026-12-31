import Foundation

nonisolated struct TextFileLines: @unchecked Sendable {
    private static let cut = NSAttributedString.Key("TextFileCut")

    let text: NSAttributedString
    let numbers: [Int: Int]

    init(_ source: NSAttributedString) {
        let text = NSMutableAttributedString(attributedString: source)
        var numbers: [Int: Int] = [:]
        var start = 0
        while start < text.length {
            numbers[start] = numbers.count + 1
            var end = Self.end(of: start, in: text)
            while end - start > TextFile.paragraphCharacters {
                let next = text.mutableString.rangeOfComposedCharacterSequence(at: start + TextFile.paragraphCharacters)
                start = next.location > start ? next.location : NSMaxRange(next)
                guard start < end else { break }
                text.insert(NSAttributedString(string: "\u{2029}", attributes: [Self.cut: true]), at: start)
                start += 1
                end += 1
            }
            start = end + 1
        }
        self.text = text
        self.numbers = numbers
    }

    private static func end(of start: Int, in text: NSMutableAttributedString) -> Int {
        let lineBreak = text.mutableString.range(of: "\n", range: NSRange(start..<text.length))
        return lineBreak.location == NSNotFound ? text.length : lineBreak.location
    }

    static func copied(_ selected: NSAttributedString) -> String {
        let text = NSMutableAttributedString(attributedString: selected)
        text.enumerateAttribute(cut, in: NSRange(0..<text.length), options: .reverse) { value, range, _ in
            if value != nil { text.deleteCharacters(in: range) }
        }
        return text.string
    }
}
