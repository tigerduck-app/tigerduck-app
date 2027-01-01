import Foundation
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
        ("scores.csv", .quickLook),
        ("archive.zip", .quickLook),
        ("output", .textIfReadable),
        ("README.TXT", .textIfReadable),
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

        #expect(TextFileLines(NSAttributedString(string: loaded.text)).numbers == [0: 1, 2: 2, 4: 3])
    }

    @Test("a .m file is MATLAB unless it imports like Objective-C")
    func matlabOrObjectiveC() throws {
        let matlab = try Self.file("plot.m", Data("x = linspace(0, 1);\nplot(x)\n".utf8))
        let objc = try Self.file("App.m", Data("#import <Foundation/Foundation.h>\n@implementation A\n@end\n".utf8))

        #expect(TextFile.load(matlab, language: "matlab")?.language == "matlab")
        #expect(TextFile.load(objc, language: "matlab")?.language == "objectivec")
    }

    @Test("each line is numbered once, and a line past the paragraph limit goes on unnumbered")
    func lineNumbers() {
        let long = String(repeating: "a", count: TextFile.paragraphCharacters + 5)
        let lines = TextFileLines(NSAttributedString(string: "one\n\n\(long)\nlast"))
        let paragraphs = lines.text.string.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\u{2029}" }

        #expect(paragraphs.map(\.count) == [3, 0, TextFile.paragraphCharacters, 5, 4])
        #expect(lines.numbers == [0: 1, 4: 2, 5: 3, 5 + long.count + 2: 4])
        #expect(TextFileLines(NSAttributedString(string: "a\nb\n")).numbers == [0: 1, 2: 2])

        let full = String(repeating: "a", count: TextFile.paragraphCharacters) + "\nb"
        #expect(TextFileLines(NSAttributedString(string: full)).text.string == full)
    }

    @Test("copied text is the file's own, across lines and past the paragraph limit")
    func copied() {
        let long = String(repeating: "a", count: TextFile.paragraphCharacters - 1) + "👩‍👩‍👧" + String(repeating: "b", count: TextFile.paragraphCharacters * 2)
        let file = "one\n\t\(long)\n\u{2029}last\n"
        let shown = TextFileLines(NSAttributedString(string: file)).text

        #expect(shown.length > file.utf16.count)
        #expect(TextFileLines.copied(shown) == file)
    }

    @Test("the viewer starts at the size nearest to the system's, and past the list at the system's own")
    func defaultFontSize() {
        #expect(TextFile.fontSize(nearest: 12) == 12)
        #expect(TextFile.fontSize(nearest: 17.4) == 18)
        #expect(TextFile.fontSize(nearest: 40.4) == 40)
    }
}
