import Foundation
import UniformTypeIdentifiers

/// A file shown as text in the app instead of Quick Look: source code always, and a file of a
/// type Quick Look has no viewer for when its bytes read as text.
nonisolated enum TextFile {
    static let shownBytes = 1_000_000
    /// highlight.js output is imported on the main actor, which grows slow past this.
    static let highlightedBytes = 100_000
    /// A paragraph of the viewer holds at most this many characters, so a minified line stays drawable.
    static let paragraphCharacters = 2_000
    static let fontSizes = [8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 22, 24]

    enum Route: Equatable {
        case quickLook
        case code(language: String?)
        case textIfReadable
    }

    struct Loaded: Equatable, Sendable {
        let text: String
        let language: String?
        let isTruncated: Bool
    }

    static func fontSize(nearest size: CGFloat) -> Int {
        guard let largest = fontSizes.last, size <= CGFloat(largest) else { return Int(size.rounded()) }
        return fontSizes.min { abs(CGFloat($0) - size) < abs(CGFloat($1) - size) } ?? largest
    }

    static func route(for url: URL) -> Route {
        let ext = url.pathExtension.lowercased()
        if ArchiveFormats.isArchive(url) { return .quickLook }
        if let language = languageByName[url.lastPathComponent.lowercased()] ?? languageByExtension[ext] {
            return .code(language: language)
        }
        guard let type = UTType(filenameExtension: ext), !type.isDynamic else { return .textIfReadable }
        if type.conforms(to: .sourceCode) { return .code(language: nil) }
        return type.conforms(to: .content) ? .quickLook : .textIfReadable
    }

    /// The first `limit` bytes as text, or nil for a file that is not text.
    static func load(_ url: URL, language: String?, limit: Int = shownBytes) -> Loaded? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1) else { return nil }
        let isTruncated = data.count > limit
        guard let raw = decoded(isTruncated ? data.prefix(limit) : data, mayEndMidCharacter: isTruncated) else { return nil }
        // Swift reads CR LF as one character, which would hide the line break from `TextFileLines`.
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return Loaded(text: text, language: language.flatMap { $0 == "matlab" ? matlabOrObjectiveC(text) : $0 }, isTruncated: isTruncated)
    }

    /// UTF-8, UTF-16 with a byte order mark, then Big5, which older Traditional Chinese files use.
    /// A NUL or many control characters mark a binary file.
    static func decoded(_ data: Data, mayEndMidCharacter: Bool = false) -> String? {
        let cuts = mayEndMidCharacter ? [0, 1, 2, 3] : [0]
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            let even = data.prefix(data.count & ~1)
            let text = cuts.lazy.compactMap { String(data: even.dropLast($0 * 2), encoding: .utf16) }.first
            return text.flatMap { looksLikeText($0.unicodeScalars.prefix(8_192).map(\.value)) ? $0 : nil }
        }
        guard looksLikeText(data.prefix(8_192).map(UInt32.init)), !data.contains(0) else { return nil }
        let body = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data[...]
        if let text = cuts.lazy.compactMap({ String(data: body.dropLast($0), encoding: .utf8) }).first { return text }
        guard isLikelyBig5(body) else { return nil }
        return cuts.lazy.compactMap { String(data: body.dropLast($0), encoding: big5) }.first
    }

    private static func looksLikeText(_ units: [UInt32]) -> Bool {
        let controls = units.filter { $0 < 0x20 && ![0x09, 0x0A, 0x0C, 0x0D, 0x1B].contains($0) }.count
        return !units.contains(0) && controls * 100 <= units.count
    }

    /// Latin-1 and other single-byte text also decodes as Big5. Its accented letters lead with
    /// bytes from 0xC7 up, which in Big5 start rare characters, while Chinese text leads mostly
    /// with 0xA1 to 0xC6: punctuation and the common characters.
    private static func isLikelyBig5(_ data: Data.SubSequence) -> Bool {
        var common = 0
        var rare = 0
        var index = data.startIndex
        while index < data.endIndex {
            let byte = data[index]
            if byte >= 0x81 {
                if (0xA1...0xC6).contains(byte) { common += 1 } else { rare += 1 }
                index = data.index(index, offsetBy: 2, limitedBy: data.endIndex) ?? data.endIndex
            } else {
                index = data.index(after: index)
            }
        }
        return common > 0 && common >= rare
    }

    private static let big5 = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5_HKSCS_1999.rawValue))
    )

    /// MATLAB and Objective-C share `.m`; course files are mostly MATLAB.
    private static func matlabOrObjectiveC(_ text: String) -> String {
        let head = text.prefix(4_000)
        return ["#import", "#include", "@interface", "@implementation"].contains { head.contains($0) } ? "objectivec" : "matlab"
    }

    private static let languageByName: [String: String] = [
        "makefile": "makefile", "gnumakefile": "makefile", "dockerfile": "dockerfile",
    ]

    /// highlight.js names of the languages HighlightSwift bundles, by extension.
    private static let languageByExtension: [String: String] = [
        "c": "c", "h": "c",
        "cpp": "cpp", "cc": "cpp", "cxx": "cpp", "c++": "cpp", "hpp": "cpp", "hh": "cpp", "hxx": "cpp",
        "ino": "arduino", "cs": "csharp", "java": "java", "kt": "kotlin", "kts": "kotlin", "scala": "scala",
        "swift": "swift", "m": "matlab", "mm": "objectivec", "go": "go", "rs": "rust", "dart": "dart",
        "py": "python", "pyw": "python", "rb": "ruby", "php": "php", "pl": "perl", "pm": "perl", "lua": "lua",
        "r": "r", "jl": "julia", "hs": "haskell", "ex": "elixir", "exs": "elixir", "erl": "erlang",
        "clj": "clojure", "lisp": "lisp", "lsp": "lisp", "el": "lisp", "elm": "elm", "nix": "nix", "awk": "awk",
        "js": "javascript", "mjs": "javascript", "cjs": "javascript", "jsx": "javascript",
        "ts": "typescript", "tsx": "typescript", "css": "css", "scss": "scss", "less": "less",
        "json": "json", "ipynb": "json", "yaml": "yaml", "yml": "yaml", "toml": "toml", "xml": "xml",
        "sh": "bash", "bash": "bash", "zsh": "bash", "sql": "sql", "graphql": "graphql", "proto": "protobuf",
        "md": "markdown", "markdown": "markdown", "tex": "latex", "diff": "diff", "patch": "diff",
        "gradle": "gradle", "vb": "vbnet", "bas": "basic", "pas": "delphi", "applescript": "applescript",
    ]
}
