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
    @State private var plain: TextFileLines?
    @State private var highlighted: (dark: Bool, lines: TextFileLines)?
    @Environment(\.dismiss) private var dismiss

    private var fontSize: Int { chosenFontSize ?? TextFile.fontSize(nearest: defaultFontSize) }
    private var fontSizes: [Int] { Set(TextFile.fontSizes + [TextFile.fontSize(nearest: defaultFontSize), fontSize]).sorted() }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if file.loaded.isTruncated { truncationNote }
                if let lines = highlighted.flatMap({ $0.dark == darkTheme ? $0.lines : nil }) ?? plain {
                    TextFileTextView(lines: lines, style: TextFileStyle(
                        fontSize: CGFloat(fontSize), wrapsLines: wrapsLines, showsLineNumbers: showsLineNumbers, showsWhitespace: showsWhitespace
                    ))
                    .ignoresSafeArea(edges: .vertical)
                } else {
                    Spacer()
                }
            }
            .background(Color.codeBackground)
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
                        Toggle(String(localized: "file_viewer_show_whitespace"), systemImage: "space", isOn: $showsWhitespace)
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
            plain = await Task.detached(priority: .userInitiated) { TextFileLines(NSAttributedString(string: text)) }.value
        }
        .task(id: darkTheme) {
            let dark = darkTheme
            guard highlighted?.dark != dark, let lines = await highlightedLines(dark: dark),
                  !Task.isCancelled, darkTheme == dark else { return }
            highlighted = (dark, lines)
        }
    }

    private var truncationNote: some View {
        Text(String(format: String(localized: "file_viewer_text_truncated"), TextFile.shownBytes.formatted(.byteCount(style: .file))))
            .font(TigerDuckTheme.Typography.caption)
            .foregroundStyle(Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.sm)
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

    private func highlightedLines(dark: Bool) async -> TextFileLines? {
        guard let language = file.loaded.language, file.loaded.text.utf8.count <= TextFile.highlightedBytes else { return nil }
        let colors: HighlightColors = dark ? .dark(.xcode) : .light(.xcode)
        guard let result = try? await Self.highlight.request(
            file.loaded.text, mode: .languageAliasIgnoreIllegal(language), colors: colors
        ) else { return nil }
        let text = result.attributedText
        return await Task.detached(priority: .userInitiated) { TextFileLines(NSAttributedString(text)) }.value
    }
}
