import Foundation
import SwiftSoup

/// Reads the school's markup as an HTML tokenizer does, start and end tags and text in page
/// order, without building a tree: the pages close elements they never opened.
nonisolated enum Markup {
    enum Event: Equatable {
        case start(String, [String: String])
        case end(String)
        case text(String)
    }

    static func unixLines(_ html: String) -> String {
        html.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    static func withoutComments(_ html: String) -> String {
        html.replacing(#/<!--.*?-->/#.dotMatchesNewlines(), with: "")
    }

    static func unescape(_ text: String) -> String {
        text.contains("&") ? ((try? Entities.unescape(text)) ?? text) : text
    }

    static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A fragment's text: tags as spaces, entities decoded, whitespace collapsed.
    static func text(_ fragment: String) -> String {
        collapsed(unescape(fragment.replacing(#/<[^>]+>/#, with: " ")))
    }

    static func events(_ html: String) -> [Event] {
        let scalars = Array(html.unicodeScalars)
        var events: [Event] = []
        var index = 0
        var textStart = 0

        func string(_ range: Range<Int>) -> String {
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars[range])
            return String(view)
        }
        func holds(_ needle: [Unicode.Scalar], at position: Int, ignoringCase: Bool = false) -> Bool {
            guard position + needle.count <= scalars.count else { return false }
            return needle.indices.allSatisfy { offset in
                let found = scalars[position + offset]
                return ignoringCase ? found.properties.lowercaseMapping == needle[offset].properties.lowercaseMapping
                    : found == needle[offset]
            }
        }
        func find(_ needle: String, from start: Int, ignoringCase: Bool = false) -> Int? {
            let target = Array(needle.unicodeScalars)
            guard let first = target.first else { return nil }
            var position = start
            while position + target.count <= scalars.count {
                if (ignoringCase || scalars[position] == first), holds(target, at: position, ignoringCase: ignoringCase) {
                    return position
                }
                position += 1
            }
            return nil
        }
        func flush(to end: Int) {
            if end > textStart { events.append(.text(unescape(string(textStart..<end)))) }
        }
        func isNameScalar(_ scalar: Unicode.Scalar) -> Bool {
            scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
        }
        func isSpace(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\n" || scalar == "\t" || scalar == "\u{0C}" }

        while index < scalars.count {
            guard scalars[index] == "<", index + 1 < scalars.count else { index += 1; continue }
            let next = scalars[index + 1]
            if holds(Array("<!--".unicodeScalars), at: index) {
                flush(to: index)
                index = (find("-->", from: index + 4).map { $0 + 3 }) ?? scalars.count
                textStart = index
            } else if next == "!" || next == "?" {
                flush(to: index)
                index = (find(">", from: index).map { $0 + 1 }) ?? scalars.count
                textStart = index
            } else if next == "/" {
                var cursor = index + 2
                while cursor < scalars.count, isNameScalar(scalars[cursor]) { cursor += 1 }
                guard cursor > index + 2 else { index += 1; continue }
                flush(to: index)
                events.append(.end(string((index + 2)..<cursor).lowercased()))
                index = (find(">", from: cursor).map { $0 + 1 }) ?? scalars.count
                textStart = index
            } else if next.isASCII && next.properties.isAlphabetic {
                var cursor = index + 1
                while cursor < scalars.count, isNameScalar(scalars[cursor]) { cursor += 1 }
                let tag = string((index + 1)..<cursor).lowercased()
                var attributes: [String: String] = [:]
                while cursor < scalars.count, scalars[cursor] != ">" {
                    if isSpace(scalars[cursor]) || scalars[cursor] == "/" { cursor += 1; continue }
                    let nameStart = cursor
                    while cursor < scalars.count, !isSpace(scalars[cursor]), !["=", ">", "/"].contains(scalars[cursor]) {
                        cursor += 1
                    }
                    let name = string(nameStart..<cursor).lowercased()
                    while cursor < scalars.count, isSpace(scalars[cursor]) { cursor += 1 }
                    var value = ""
                    if cursor < scalars.count, scalars[cursor] == "=" {
                        cursor += 1
                        while cursor < scalars.count, isSpace(scalars[cursor]) { cursor += 1 }
                        if cursor < scalars.count, scalars[cursor] == "\"" || scalars[cursor] == "'" {
                            let quote = scalars[cursor]
                            let end = scalars[(cursor + 1)...].firstIndex(of: quote) ?? scalars.count
                            value = string((cursor + 1)..<end)
                            cursor = min(end + 1, scalars.count)
                        } else {
                            let valueStart = cursor
                            while cursor < scalars.count, !isSpace(scalars[cursor]), scalars[cursor] != ">" { cursor += 1 }
                            value = string(valueStart..<cursor)
                        }
                    }
                    if !name.isEmpty { attributes[name] = unescape(value) }
                }
                flush(to: index)
                events.append(.start(tag, attributes))
                index = min(cursor + 1, scalars.count)
                textStart = index
                if tag == "script" || tag == "style" {
                    let end = find("</\(tag)", from: index, ignoringCase: true) ?? scalars.count
                    if end > index { events.append(.text(string(index..<end))) }
                    index = end
                    textStart = end
                }
            } else {
                index += 1
            }
        }
        flush(to: scalars.count)
        return events
    }
}
