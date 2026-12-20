import SwiftUI

struct MoodlePageTextEntry: Hashable {
    enum Anchor: Hashable {
        case module(cmid: Int)
        case section(number: Int)
    }

    let courseId: Int
    let sectionName: String
    let text: MoodlePageText
    let anchor: Anchor?

    var page: MoodlePage {
        switch anchor {
        case .module(let cmid): .course(courseId, anchor: "module-\(cmid)")
        case .section(let number): .course(courseId, anchor: "section-\(number)")
        case nil: .course(courseId)
        }
    }
}

struct MoodlePageTextView: View {
    let store: MoodleCourseStore
    let entry: MoodlePageTextEntry

    @State private var files = MoodleFileOpener()

    var body: some View {
        MoodleArticleView(
            markdown: MoodleText.pageMarkdown(fromHTML: entry.text.html),
            page: entry.page,
            files: files,
            images: MoodleInlineImages(alts: MoodleText.imageAlts(inHTML: entry.text.html)) { [store] url, maxPixelSize in
                await store.inlineImage(url, maxPixelSize: maxPixelSize)
            }
        ) {
            if !entry.sectionName.isEmpty {
                Text(entry.sectionName)
                    .font(TigerDuckTheme.Typography.title)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHeading(.h1)
            }
        } footer: {
            EmptyView()
        }
        .moodleFilePresentation(files)
    }
}

/// A label or a section summary in a Materials card. It opens its page when two lines cut its
/// text or its HTML holds more than text.
struct MoodleTextRow: View {
    let text: MoodlePageText
    let open: () -> Void

    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    private var opens: Bool { text.hasRichContent || fullHeight > shownHeight + 1 }

    var body: some View {
        if opens {
            Button(action: open) { row }
                .buttonStyle(.plain)
                .moodleRowHover()
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, TigerDuckTheme.Spacing.lg)
        .padding(.trailing, TigerDuckTheme.Spacing.md)
        .padding(.vertical, TigerDuckTheme.Spacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.text.isEmpty ? mediaNames.joined(separator: ", ") : text.text)
        .accessibilityAddTraits(opens ? .isButton : [])
    }

    @ViewBuilder
    private var content: some View {
        if text.text.isEmpty {
            Text(mediaNames.map { "[\($0)]" }.joined(separator: " "))
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
        } else {
            Text(text.text)
                .lineLimit(2)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { shownHeight = $0 }
                .background(alignment: .topLeading) {
                    Text(text.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
                }
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var mediaNames: [String] { text.media.map { String(localized: $0.nameKey) } }
}

private extension MoodlePageMedia {
    var nameKey: LocalizedStringResource {
        switch self {
        case .image: "moodle_materials_image_label"
        case .video: "moodle_materials_video_label"
        case .website: "moodle_materials_website_label"
        case .audio: "moodle_materials_audio_label"
        }
    }
}
