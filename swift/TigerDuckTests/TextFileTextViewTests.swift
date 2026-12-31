#if os(iOS)
import SwiftUI
import Testing
@testable import TigerDuck

@MainActor
struct TextFileTextViewTests {
    private static let plain = TextFileStyle(fontSize: 12, wrapsLines: true, showsLineNumbers: false, showsWhitespace: false)

    @Test("a mark stays inside its own space or tab", arguments: [
        ("a", " ", "b"), ("", "\t", "a"), (String(repeating: "a", count: 15), "\t", "b"), ("a", "\u{3000}", "b"),
        ("a", "\u{2003}", "b"), ("課", " ", "程"), ("👩‍👩‍👧", " ", "a"),
    ])
    func whitespaceMark(before: String, space: String, after: String) throws {
        let marked = try #require(try Self.changedArea(before + space + after) { $0.showsWhitespace = true })

        let start = Self.width(before)
        let end = Self.width(before + space + after) - Self.width(after)
        #expect(marked.minX >= start - 1)
        #expect(marked.maxX <= end + 1)
    }

    @Test("a mark on a wrapped line stays inside its own space or tab on that line", arguments: [" ", "\t"])
    func wrappedMark(space: String) throws {
        let firstLine = String(repeating: "a", count: 8)
        let marked = try #require(try Self.changedArea("\(firstLine)b\(space)c", width: Self.width(firstLine) + 1) { $0.showsWhitespace = true })

        #expect(marked.minX >= Self.width("b") - 1)
        #expect(marked.maxX <= Self.width("b\(space)c") - Self.width("c") + 1)
        #expect(marked.minY >= Self.lineHeight - 1)
        #expect(marked.maxY <= Self.lineHeight * 2)
    }

    @Test("text without whitespace gets no mark", arguments: ["ab", "課程"])
    func noMark(line: String) throws {
        #expect(try Self.changedArea(line) { $0.showsWhitespace = true } == nil)
    }

    @Test("a wrapped line has its number beside its first line only")
    func lineNumber() throws {
        let number = try #require(try Self.changedArea(String(repeating: "a", count: 12), width: Self.width("aaaaaaaa") + 1) { $0.showsLineNumbers = true })

        #expect(number.maxX <= 0)
        #expect(number.maxY <= Self.lineHeight)
    }

    @Test("a setting changed while scrolled keeps the line at the top", arguments: [
        TextFileStyle(fontSize: 12, wrapsLines: true, showsLineNumbers: true, showsWhitespace: true),
        TextFileStyle(fontSize: 20, wrapsLines: true, showsLineNumbers: false, showsWhitespace: false),
        TextFileStyle(fontSize: 12, wrapsLines: false, showsLineNumbers: false, showsWhitespace: false),
    ])
    func keepsPlace(style: TextFileStyle) async throws {
        try await Self.changesAtSamePlace(from: Self.plain, to: style)
        try await Self.changesAtSamePlace(from: style, to: Self.plain)
    }

    private static func changesAtSamePlace(from old: TextFileStyle, to style: TextFileStyle) async throws {
        let (window, host, view) = try show(old)
        view.contentOffset.y = 3_000 - view.adjustedContentInset.top
        view.layoutIfNeeded()
        let top = try lineAtTop(of: view)

        host.rootView = TextFileTextView(lines: long, style: style)
        window.layoutIfNeeded()

        #expect(try lineAtTop(of: view) == top)
        try await waitUntil { (view.contentSize.width > view.bounds.width) == !style.wrapsLines }
    }

    @Test("a setting changed while scrolled sideways moves the text neither way")
    func keepsSidewaysPlace() async throws {
        var style = Self.plain
        style.wrapsLines = false
        let (window, host, view) = try Self.show(style)
        try await waitUntil { view.contentSize.width > view.bounds.width }
        let place = CGPoint(x: 60, y: -view.adjustedContentInset.top)
        view.contentOffset = place

        let width = view.contentSize.width
        style.fontSize = 20
        host.rootView = TextFileTextView(lines: Self.long, style: style)
        window.layoutIfNeeded()

        try await waitUntil { view.contentSize.width > width }
        #expect(view.contentOffset == place)
    }

    @Test("smaller text at the end of the file leaves no empty space below it")
    func staysInside() async throws {
        var style = Self.plain
        style.fontSize = 24
        let (window, host, view) = try Self.show(style)
        view.contentOffset.y = view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height
        view.layoutIfNeeded()
        let height = view.contentSize.height

        host.rootView = TextFileTextView(lines: Self.long, style: Self.plain)
        window.layoutIfNeeded()

        try await waitUntil { view.contentSize.height < height }
        #expect(view.contentOffset.y + view.bounds.height <= view.contentSize.height + view.adjustedContentInset.bottom + 1)
    }

    @Test("a right-to-left line starts beside its number and its marks stay between the words")
    func rightToLeft() throws {
        let text = "\u{5E9}\u{5DC}\u{5D5}\u{5DD} \u{5E2}\u{5D5}\u{5DC}\u{5DD}"
        let marked = try #require(try Self.changedArea(text) { $0.showsWhitespace = true })

        let lastWord = Self.width(String(text.suffix(4)))
        #expect(marked.minX >= lastWord - 1)
        #expect(marked.maxX <= lastWord + Self.width(" ") + 1)
        #expect(try #require(try Self.changedArea(text) { $0.showsLineNumbers = true }).maxX <= 0)
    }

    @Test("a setting changed inside a line of many rows keeps the row at the top")
    func keepsRow() throws {
        let words = (1...1_500).map { "\($0) words" }.joined(separator: " ")
        let lines = TextFileLines(NSAttributedString(string: words))
        let (window, host, view) = try Self.show(Self.plain, lines)
        view.contentOffset.y = 1_000 - view.adjustedContentInset.top
        view.layoutIfNeeded()
        let top = try Self.offsetAtTop(of: view)

        var style = Self.plain
        style.showsWhitespace = true
        host.rootView = TextFileTextView(lines: lines, style: style)
        window.layoutIfNeeded()

        #expect(try Self.offsetAtTop(of: view) == top)
    }

    @Test("a selection holds the file's own text, across lines and past the paragraph limit")
    func selection() throws {
        let long = String(repeating: "a", count: TextFile.paragraphCharacters * 2)
        let (_, _, view) = try Self.show(Self.plain, TextFileLines(NSAttributedString(string: "one\n\(long)\nlast")))

        view.selectedRange = NSRange(location: 1, length: (view.text as NSString).length - 3)

        #expect(view.selectedFileText == "ne\n\(long)\nla")
    }

    private static let long = TextFileLines(NSAttributedString(
        string: (1...400).map { "\($0) some words that wrap around in a narrow view\n" }.joined()
    ))

    private static func show(
        _ style: TextFileStyle, _ lines: TextFileLines = long
    ) throws -> (UIWindow, UIHostingController<TextFileTextView>, CodeTextView) {
        let host = UIHostingController(rootView: TextFileTextView(lines: lines, style: style))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 400))
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        return (window, host, try #require(textView(in: host.view)))
    }

    private static func textView(in view: UIView) -> CodeTextView? {
        view as? CodeTextView ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
    }

    private static func offsetAtTop(of view: UITextView) throws -> Int {
        let top = CGPoint(x: view.contentOffset.x, y: view.contentOffset.y + view.adjustedContentInset.top + 1)
        return view.offset(from: view.beginningOfDocument, to: try #require(view.closestPosition(to: top)))
    }

    private static func lineAtTop(of view: UITextView) throws -> Substring {
        let text = view.text as NSString
        let line = text.lineRange(for: NSRange(location: try offsetAtTop(of: view), length: 0))
        return text.substring(with: line).prefix { $0 != " " }
    }

    private static let lineHeight = shown("a").size().height

    private static func width(_ text: String) -> CGFloat { shown(text).size().width }

    private static func shown(_ text: String) -> NSAttributedString {
        let layout = TextFileLayout()
        layout.use(TextFileLines(NSAttributedString(string: text)), plain)
        return layout.shown
    }

    private static func changedArea(
        _ text: String, width: CGFloat = 10_000, _ change: (inout TextFileStyle) -> Void
    ) throws -> CGRect? {
        var changed = plain
        change(&changed)
        let (old, new) = (try pixels(of: text, plain, width: width), try pixels(of: text, changed, width: width))
        let differing = zip(old.bytes, new.bytes).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        guard let first = differing.first, let last = differing.last else { return nil }
        let columns = differing.map { $0 % old.bytesPerRow / 4 }
        let (left, right) = (try #require(columns.min()), try #require(columns.max()))
        let rows = first / old.bytesPerRow...last / old.bytesPerRow
        return CGRect(x: left, y: rows.lowerBound, width: right - left, height: rows.upperBound - rows.lowerBound).offsetBy(dx: -margin, dy: 0)
    }

    private static let margin: CGFloat = 40

    private static func pixels(of text: String, _ style: TextFileStyle, width: CGFloat) throws -> (bytes: Data, bytesPerRow: Int) {
        let layout = TextFileLayout()
        layout.use(TextFileLines(NSAttributedString(string: text)), style)
        let (storage, manager) = (NSTextContentStorage(), NSTextLayoutManager())
        let container = NSTextContainer(size: CGSize(width: width, height: 0))
        container.lineFragmentPadding = 0
        manager.delegate = layout
        manager.textContainer = container
        storage.addTextLayoutManager(manager)
        storage.attributedString = layout.shown
        manager.ensureLayout(for: manager.documentRange)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 60), format: format).image { context in
            manager.enumerateTextLayoutFragments(from: nil) {
                $0.draw(at: CGPoint(x: margin, y: $0.layoutFragmentFrame.minY), in: context.cgContext)
                return true
            }
        }
        let picture = try #require(image.cgImage)
        return (try #require(picture.dataProvider?.data as Data?), picture.bytesPerRow)
    }
}
#endif
