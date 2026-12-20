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
    @Default(.textFileTextZoom) private var textZoom
    @State private var plainRows: [TextFileRow]?
    @State private var highlighted: (dark: Bool, rows: [TextFileRow])?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TextFileLines(
                rows: highlighted.flatMap { $0.dark == darkTheme ? $0.rows : nil } ?? plainRows ?? [],
                wrapsLines: wrapsLines,
                showsLineNumbers: showsLineNumbers,
                textZoom: PageZoom.textSize.clamped(textZoom),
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
                        TextSizeControl(.textFileTextZoom)
                        Toggle(String(localized: "file_viewer_wrap_lines"), isOn: $wrapsLines)
                        Toggle(String(localized: "file_viewer_line_numbers"), isOn: $showsLineNumbers)
                        Toggle(String(localized: "file_viewer_dark_theme"), isOn: $darkTheme)
                    } label: {
                        Label(String(localized: "action_more_actions"), systemImage: "ellipsis.circle")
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
    let textZoom: Int
    let note: String?
    @ScaledMetric(relativeTo: .footnote) private var footnoteSize: CGFloat = 13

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
            .font(.system(size: footnoteSize * CGFloat(textZoom) / 100, design: .monospaced))
            .textSelection(.enabled)
            .padding(TigerDuckTheme.Spacing.lg)
        }
        .background(Self.paper)
    }

    /// Xcode's default editor backgrounds, which the highlight theme's colors are made for.
    private static let paper = Color.adaptive(light: .white, dark: Color(hex: 0x1F1F24))

    private func row(_ row: TextFileRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.md) {
            if showsLineNumbers {
                ZStack(alignment: .trailing) {
                    Text(verbatim: String(repeating: "8", count: String(rows.count).count)).hidden()
                    if let lineNumber = row.lineNumber { Text(verbatim: "\(lineNumber)") }
                }
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            }
            Text(row.text)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: !wrapsLines, vertical: true)
                .frame(maxWidth: wrapsLines ? .infinity : nil, alignment: .leading)
        }
    }
}
