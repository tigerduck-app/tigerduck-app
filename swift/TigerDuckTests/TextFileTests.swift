import Foundation
import SwiftUI
import Testing
@testable import TigerDuck

struct TextFileTests {
    private static func file(_ name: String, _ data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    @Test("source code is shown as text with its language, and what Quick Look shows stays there", arguments: [
        ("main.c", TextFile.Route.code(language: "c")),
        ("lib.RS", .code(language: "rust")),
        ("Makefile", .code(language: "makefile")),
        ("notes.ipynb", .code(language: "json")),
        ("slides.pdf", .quickLook),
        ("photo.jpg", .quickLook),
        ("report.docx", .quickLook),
        ("readme.txt", .quickLook),
        ("archive.zip", .quickLook),
        ("output", .textIfReadable),
        ("data.zzzq", .textIfReadable),
    ])
    func routes(_ name: String, _ route: TextFile.Route) {
        #expect(TextFile.route(for: URL(fileURLWithPath: "/tmp/\(name)")) == route)
    }

    @Test("UTF-8, UTF-16 and Big5 read as text, and a binary file does not")
    func decoding() throws {
        #expect(TextFile.decoded(Data("int main() {}\n".utf8)) == "int main() {}\n")
        #expect(TextFile.decoded(Data([0xEF, 0xBB, 0xBF]) + Data("ok".utf8)) == "ok")
        #expect(TextFile.decoded(try #require("期中考".data(using: .utf16))) == "期中考")
        let big5 = try #require("課程".data(using: String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5_HKSCS_1999.rawValue))
        )))
        #expect(TextFile.decoded(big5) == "課程")
        #expect(TextFile.decoded(Data([0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01, 0x01, 0x00])) == nil)
        #expect(TextFile.decoded(Data([0xFF, 0xFE, 0x01, 0x00, 0x02, 0x00, 0x03, 0x00])) == nil)
        #expect(TextFile.decoded(try #require("café = 1; résumé = 2".data(using: .isoLatin1))) == nil)
        #expect(TextFile.decoded(Data((0..<64).map { UInt8($0 % 8 + 1) })) == nil)
    }

    @Test("a file past the limit shows its start, never half a character")
    func truncation() throws {
        let url = try Self.file("long.py", Data(String(repeating: "課", count: 10).utf8))

        let loaded = try #require(TextFile.load(url, language: "python", limit: 7))

        #expect(loaded.text == "課課")
        #expect(loaded.isTruncated)
        #expect(loaded.language == "python")
    }

    @Test("Windows and classic Mac line breaks become rows")
    func lineBreaks() throws {
        let url = try Self.file("a.c", Data("a\r\nb\rc".utf8))

        let loaded = try #require(TextFile.load(url, language: "c"))

        #expect(TextFileRow.rows(of: AttributedString(loaded.text)).map(\.lineNumber) == [1, 2, 3])
    }

    @Test("a .m file is MATLAB unless it imports like Objective-C")
    func matlabOrObjectiveC() throws {
        let matlab = try Self.file("plot.m", Data("x = linspace(0, 1);\nplot(x)\n".utf8))
        let objc = try Self.file("App.m", Data("#import <Foundation/Foundation.h>\n@implementation A\n@end\n".utf8))

        #expect(TextFile.load(matlab, language: "matlab")?.language == "matlab")
        #expect(TextFile.load(objc, language: "matlab")?.language == "objectivec")
    }

    @Test("rows number each line once, and a line past the row limit continues unnumbered")
    func rows() {
        let long = String(repeating: "a", count: TextFile.rowCharacters + 5)
        let rows = TextFileRow.rows(of: AttributedString("one\n\n\(long)\nlast"))

        #expect(rows.map(\.lineNumber) == [1, 2, 3, nil, 4])
        #expect(TextFileRow.rows(of: AttributedString("a\nb\n")).map(\.lineNumber) == [1, 2])
        #expect(rows.map { String($0.text.characters) } == ["one", "", String(long.prefix(TextFile.rowCharacters)), "aaaaa", "last"])
    }

    @Test("the viewer starts at the size nearest to the system's, and past the list at the system's own")
    func defaultFontSize() {
        #expect(TextFile.fontSize(nearest: 12) == 12)
        #expect(TextFile.fontSize(nearest: 17.4) == 18)
        #expect(TextFile.fontSize(nearest: 40.4) == 40)
    }

    @MainActor
    @Test("a blank line is as tall as a line with text", arguments: [false, true], [nil, 1])
    func blankLine(showsWhitespace: Bool, lineNumber: Int?) throws {
        let blank = try Self.image("", showsWhitespace: showsWhitespace, lineNumber: lineNumber)
        #expect(try blank.height == Self.image("a", showsWhitespace: showsWhitespace, lineNumber: lineNumber).height)
    }

    @MainActor
    @Test("a mark stays inside its own space or tab", arguments: [
        ("a", " ", "b"), ("", "\t", "a"), (String(repeating: "a", count: 15), "\t", "b"), ("a", "\u{3000}", "b"),
        ("a", "\u{2003}", "b"), ("課", " ", "程"), ("👩‍👩‍👧", " ", "a"), ("\u{0C}a", " ", "b"),
    ])
    func whitespaceMark(before: String, space: String, after: String) throws {
        var line = AttributedString(before)
        line.foregroundColor = .red
        line += AttributedString(space + after)
        let marked = try #require(try Self.markedArea(line))

        let start = before.isEmpty ? 0 : try Self.image(AttributedString(before)).width
        let end = try Self.image(line).width - Self.image(AttributedString(after)).width
        #expect(marked.columns.lowerBound >= start - 2)
        #expect(marked.columns.upperBound <= end + 2)
    }

    @MainActor
    @Test("a mark on a wrapped line stays inside its own space or tab on that line", arguments: [" ", "\t"])
    func wrappedMark(space: String) throws {
        let firstLine = String(repeating: "a", count: 8)
        let width = try Self.image(AttributedString(firstLine)).width
        let lineHeight = try Self.image("a").height

        let marked = try #require(try Self.markedArea(AttributedString("\(firstLine)b\(space)c"), wrappedTo: CGFloat(width)))

        let start = try Self.image("b").width
        let end = try Self.image(AttributedString("b\(space)c")).width - Self.image("c").width
        #expect(marked.columns.lowerBound >= start - 2)
        #expect(marked.columns.upperBound <= end + 2)
        #expect(marked.rows.lowerBound >= lineHeight - 1)
        #expect(marked.rows.upperBound <= lineHeight * 2)
    }

    @MainActor
    @Test("text without whitespace gets no mark", arguments: ["ab", "課程"])
    func noMark(line: String) throws {
        #expect(try Self.markedArea(AttributedString(line)) == nil)
    }

    @MainActor
    private static func markedArea(
        _ line: AttributedString, wrappedTo width: CGFloat? = nil
    ) throws -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>)? {
        let plain = try image(line, wrappedTo: width)
        let marked = try image(line, showsWhitespace: true, wrappedTo: width)
        let (old, new) = (try #require(plain.dataProvider?.data as Data?), try #require(marked.dataProvider?.data as Data?))
        let changed = zip(old, new).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        let columns = changed.map { $0 % plain.bytesPerRow / (plain.bitsPerPixel / 8) }
        guard let left = columns.min(), let right = columns.max(), let top = changed.first, let bottom = changed.last else { return nil }
        return (left...right, top / plain.bytesPerRow...bottom / plain.bytesPerRow)
    }

    @MainActor
    private static func image(
        _ line: AttributedString, showsWhitespace: Bool = false, lineNumber: Int? = nil, wrappedTo width: CGFloat? = nil
    ) throws -> CGImage {
        let row = TextFileRowView(
            row: TextFileRow(id: 0, lineNumber: lineNumber, text: line), widestLineNumber: lineNumber, wrapsLines: width != nil,
            showsWhitespace: showsWhitespace
        )
        let content = row.font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(width: width)
        return try #require(ImageRenderer(content: content).cgImage)
    }
}
