import Defaults
import HighlightSwift
import SwiftUI

struct ShownTextFile: Identifiable {
    let url: URL
    let loaded: TextFile.Loaded
    var id: URL { url }
}

struct TextFileViewer: View {
    let file: ShownTextFile

    @Default(.textFileWrapsLines) private var wrapsLines
    @Default(.textFileShowsLineNumbers) private var showsLineNumbers
    @Default(.textFileDarkTheme) private var darkTheme
    @Default(.textFileShowsWhitespace) private var showsWhitespace
    @Default(.textFileFontSize) private var chosenFontSize
    @ScaledMetric(relativeTo: .footnote) private var defaultFontSize: CGFloat = 12
    @State private var plainRows: [TextFileRow]?
    @State private var highlighted: (dark: Bool, rows: [TextFileRow])?
    @Environment(\.dismiss) private var dismiss

    private var fontSize: Int { chosenFontSize ?? TextFile.fontSize(nearest: defaultFontSize) }
    private var fontSizes: [Int] { Set(TextFile.fontSizes + [TextFile.fontSize(nearest: defaultFontSize), fontSize]).sorted() }

    var body: some View {
        NavigationStack {
            TextFileLines(
                rows: highlighted.flatMap { $0.dark == darkTheme ? $0.rows : nil } ?? plainRows ?? [],
                wrapsLines: wrapsLines,
                showsLineNumbers: showsLineNumbers,
                showsWhitespace: showsWhitespace,
                fontSize: CGFloat(fontSize),
                note: file.loaded.isTruncated
                    ? String(format: String(localized: "file_viewer_text_truncated"),
                             TextFile.shownBytes.formatted(.byteCount(style: .file)))
                    : nil
            )
            .navigationTitle(file.url.lastPathComponent)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "action_close")) { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    ShareLink(item: file.url) {
                        Label(String(localized: "file_viewer_share"), systemImage: "square.and.arrow.up")
                    }
                    Menu {
                        fontSizeMenu
                        if #available(macOS 15, *) {
                            Toggle(String(localized: "file_viewer_show_whitespace"), systemImage: "space", isOn: $showsWhitespace)
                        }
                        Toggle(String(localized: "file_viewer_wrap_lines"), systemImage: "text.append", isOn: $wrapsLines)
                        Toggle(String(localized: "file_viewer_line_numbers"), systemImage: "list.number", isOn: $showsLineNumbers)
                        Toggle(String(localized: "file_viewer_dark_theme"), systemImage: "moon", isOn: $darkTheme)
                    } label: {
                        Label(String(localized: "action_more_actions"), systemImage: "ellipsis")
                    }
                }
            }
        }
        .preferredColorScheme(darkTheme ? .dark : .light)
        .task {
            let text = file.loaded.text
            plainRows = await Task.detached(priority: .userInitiated) { TextFileRow.rows(of: AttributedString(text)) }.value
        }
        .task(id: darkTheme) {
            let dark = darkTheme
            guard highlighted?.dark != dark, let rows = await highlightedRows(dark: dark),
                  !Task.isCancelled, darkTheme == dark else { return }
            highlighted = (dark, rows)
        }
    }

    private var fontSizeMenu: some View {
        let title = String(format: String(localized: "file_viewer_font_size"), "\(fontSize)px")
        return Menu(title, systemImage: "textformat.size") {
            Picker(title, selection: Binding { fontSize } set: { chosenFontSize = $0 }) {
                ForEach(fontSizes, id: \.self) { Text(verbatim: "\($0)px").tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private static let highlight = Highlight()

    private func highlightedRows(dark: Bool) async -> [TextFileRow]? {
        guard let language = file.loaded.language, file.loaded.text.utf8.count <= TextFile.highlightedBytes else { return nil }
        let colors: HighlightColors = dark ? .dark(.xcode) : .light(.xcode)
        guard let result = try? await Self.highlight.request(
            file.loaded.text, mode: .languageAliasIgnoreIllegal(language), colors: colors
        ) else { return nil }
        let text = result.attributedText
        return await Task.detached(priority: .userInitiated) { TextFileRow.rows(of: text) }.value
    }
}

nonisolated struct TextFileRow: Identifiable, Sendable {
    let id: Int
    /// Nil on a row that continues a line cut at `TextFile.rowCharacters`.
    let lineNumber: Int?
    let text: AttributedString

    static func rows(of text: AttributedString) -> [TextFileRow] {
        var rows: [TextFileRow] = []
        var lineNumber = 1
        var start = text.startIndex
        func append(upTo end: AttributedString.Index) {
            var segmentStart = start
            var first = true
            repeat {
                let segmentEnd = text.characters.index(segmentStart, offsetBy: TextFile.rowCharacters, limitedBy: end) ?? end
                rows.append(TextFileRow(id: rows.count, lineNumber: first ? lineNumber : nil, text: AttributedString(text[segmentStart..<segmentEnd])))
                segmentStart = segmentEnd
                first = false
            } while segmentStart < end
            lineNumber += 1
        }
        let end = text.characters.last == "\n" ? text.characters.index(before: text.endIndex) : text.endIndex
        var index = text.startIndex
        while index < end {
            if text.characters[index] == "\n" {
                append(upTo: index)
                start = text.characters.index(after: index)
            }
            index = text.characters.index(after: index)
        }
        append(upTo: end)
        return rows
    }
}

private struct TextFileLines: View {
    let rows: [TextFileRow]
    let wrapsLines: Bool
    let showsLineNumbers: Bool
    let showsWhitespace: Bool
    let fontSize: CGFloat
    let note: String?

    var body: some View {
        ScrollView(wrapsLines ? .vertical : [.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let note {
                    Text(note)
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.bottom, TigerDuckTheme.Spacing.sm)
                }
                if !wrapsLines, let widest = rows.max(by: { $0.text.characters.count < $1.text.characters.count }) {
                    row(widest).hidden().frame(height: 0)
                }
                ForEach(rows) { row($0) }
            }
            .font(.system(size: fontSize, design: .monospaced))
            .textSelection(.enabled)
            .padding(TigerDuckTheme.Spacing.lg)
        }
        .background(Color.codeBackground)
    }

    private func row(_ row: TextFileRow) -> some View {
        TextFileRowView(
            row: row, widestLineNumber: showsLineNumbers ? rows.count : nil, wrapsLines: wrapsLines, showsWhitespace: showsWhitespace
        )
    }
}

struct TextFileRowView: View {
    let row: TextFileRow
    let widestLineNumber: Int?
    let wrapsLines: Bool
    let showsWhitespace: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.md) {
            if let widestLineNumber {
                ZStack(alignment: .trailing) {
                    Text(verbatim: String(repeating: "8", count: String(widestLineNumber).count)).hidden()
                    if let lineNumber = row.lineNumber { Text(verbatim: "\(lineNumber)") }
                }
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            }
            text
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: !wrapsLines, vertical: true)
                .frame(maxWidth: wrapsLines ? .infinity : nil, alignment: .leading)
        }
    }

    @ViewBuilder
    private var text: some View {
        if row.text.characters.isEmpty {
            // SwiftUI gives an empty selectable Text more height than a line of its font.
            Text(verbatim: " ").textSelection(.disabled).accessibilityHidden(true)
        } else {
            ZStack(alignment: .topLeading) {
                Text(row.text)
                if showsWhitespace, #available(macOS 15, *) {
                    // iOS 18 never calls the renderer of a selectable Text.
                    Text(row.text)
                        .textRenderer(WhitespaceMarks(String(row.text.characters)))
                        .textSelection(.disabled)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

@available(macOS 15, *)
struct WhitespaceMarks: TextRenderer {
    private static let breaksWithoutGlyph: Set<UInt16> = [0x0C, 0x85, 0x2028, 0x2029]

    let units: [UInt16]

    init(_ text: String) { units = Array(text.utf16.drop { Self.breaksWithoutGlyph.contains($0) }) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let glyphs = layout.flatMap { $0.flatMap { $0 } }
        guard let start = glyphs.compactMap(\.characterIndices.first).min() else { return }
        var marks = Path()
        for glyph in glyphs {
            guard let index = glyph.characterIndices.first else { continue }
            let offset = start.distance(to: index)
            guard units.indices.contains(offset) else { continue }
            Self.addMark(for: units[offset], in: glyph.typographicBounds, to: &marks)
        }
        context.stroke(marks, with: .color(.textSecondary.opacity(0.7)), style: StrokeStyle(
            lineWidth: max(1, glyphs[0].typographicBounds.ascent * 0.12), lineCap: .round, lineJoin: .round
        ))
    }

    private static func addMark(for unit: UInt16, in bounds: Text.Layout.TypographicBounds, to marks: inout Path) {
        let middle = CGPoint(x: bounds.origin.x + bounds.width / 2, y: bounds.origin.y - bounds.ascent * 0.3)
        if unit == 0x09 {
            let inset = min(bounds.ascent, bounds.width) / 4
            let (tail, tip) = (bounds.origin.x + inset, bounds.origin.x + bounds.width - inset)
            marks.move(to: CGPoint(x: tail, y: middle.y))
            marks.addLine(to: CGPoint(x: tip, y: middle.y))
            marks.move(to: CGPoint(x: tip - inset, y: middle.y - inset))
            marks.addLine(to: CGPoint(x: tip, y: middle.y))
            marks.addLine(to: CGPoint(x: tip - inset, y: middle.y + inset))
        } else if Unicode.Scalar(unit)?.properties.generalCategory == .spaceSeparator {
            marks.move(to: middle)
            marks.addLine(to: middle)
        }
    }
}
