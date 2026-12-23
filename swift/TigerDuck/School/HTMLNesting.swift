import Foundation

nonisolated enum HTMLNesting {
    /// Elements whose content is text up to their own end tag, whatever it looks like.
    private static let rawTextTags: Set<String> = [
        "iframe", "noembed", "noframes", "script", "style", "textarea", "title", "xmp",
    ]
    /// Elements with no content, or whose content the app does not show, which it would without them.
    private static let keptTags: Set<String> = [
        "applet", "area", "audio", "base", "body", "br", "button", "canvas", "col", "embed", "form", "frame", "frameset",
        "head", "hr", "html", "img", "input", "link", "math", "meta", "noscript", "object", "option", "param", "plaintext",
        "select", "source", "svg", "template", "track", "video", "wbr",
    ]
    private static let inlineTags: Set<String> = [
        "a", "abbr", "b", "big", "cite", "code", "del", "em", "font", "i", "ins", "kbd", "label", "mark", "q", "s", "small",
        "span", "strike", "strong", "sub", "sup", "tt", "u",
    ]

    static func droppingElements(of html: String, nestedPast limit: Int) -> String {
        let bytes = Array(html.utf8)
        var kept: [UInt8] = []
        var open: [String] = []
        var dropped: [String: Int] = [:]
        var index = 0
        while index < bytes.count {
            let end = bytes[index] == UInt8(ascii: "<") ? tagEnd(in: bytes, from: index) : index + 1
            let tag = bytes[index..<end]
            index = end
            let closes = tag.dropFirst().first == UInt8(ascii: "/")
            let named = tag.dropFirst(closes ? 2 : 1)
            let name = startsTagName(named) ? String(decoding: named.prefix(while: isTagNameByte), as: UTF8.self).lowercased() : ""
            if rawTextTags.contains(name) {
                if !closes { index = rawTextEnd(in: bytes, from: end, tag: name) }
                kept += bytes[tag.startIndex..<index]
                continue
            }
            if !name.isEmpty, !keptTags.contains(name) {
                let count = dropped[name, default: 0]
                if closes ? count > 0 : open.count >= limit {
                    dropped[name] = count + (closes ? -1 : 1)
                    if !inlineTags.contains(name) { kept.append(UInt8(ascii: " ")) }
                    continue
                }
                if !closes {
                    open.append(name)
                } else if let last = open.lastIndex(of: name) {
                    open.remove(at: last)
                }
            }
            kept += tag
        }
        return String(decoding: kept, as: UTF8.self)
    }

    /// HTML reads a `>` inside a quoted attribute value as part of it, and ends a comment at `--!>` too.
    private static func tagEnd(in bytes: [UInt8], from start: Int) -> Int {
        let rest = bytes[(start + 1)...]
        if rest.starts(with: "!--".utf8) {
            var from = start + 4
            while let end = bytes[from...].firstIndex(of: UInt8(ascii: ">")) {
                let text = bytes[(start + 2)..<end]
                if text.suffix(2).elementsEqual("--".utf8) || text.suffix(3).elementsEqual("--!".utf8) { return end + 1 }
                from = end + 1
            }
            return bytes.count
        }
        guard startsTagName(rest.dropFirst(rest.first == UInt8(ascii: "/") ? 1 : 0)) else { return start + 1 }
        var quote: UInt8?
        var last = UInt8(ascii: "<")
        for index in rest.indices {
            let byte = bytes[index]
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == UInt8(ascii: ">") {
                return index + 1
            } else if last == UInt8(ascii: "="), byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                quote = byte
            }
            if byte > UInt8(ascii: " ") { last = byte }
        }
        return bytes.count
    }

    private static func rawTextEnd(in bytes: [UInt8], from start: Int, tag: String) -> Int {
        let endTag = Array("</\(tag)".utf8)
        return (start..<bytes.count).first { index in
            guard bytes[index] == endTag[0] else { return false }
            let rest = bytes[index...]
            return rest.prefix(endTag.count).elementsEqual(endTag) { $0 | 0x20 == $1 }
                && rest.dropFirst(endTag.count).first.map(isTagNameByte) != true
        } ?? bytes.count
    }

    private static func startsTagName(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.first.map { UInt8(ascii: "a")...UInt8(ascii: "z") ~= $0 | 0x20 } == true
    }

    private static func isTagNameByte(_ byte: UInt8) -> Bool {
        byte > UInt8(ascii: " ") && byte != UInt8(ascii: "/") && byte != UInt8(ascii: ">")
    }
}
