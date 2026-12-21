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
}
