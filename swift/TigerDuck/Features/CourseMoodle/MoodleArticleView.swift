import MarkdownUI
import SwiftUI

struct MoodleArticleView<Header: View, Footer: View>: View {
    let markdown: String
    let page: MoodlePage
    let files: MoodleFileOpener
    var images: MoodleInlineImages? = nil
    @ViewBuilder let header: Header
    @ViewBuilder let footer: Footer

    @Environment(AppEnvironment.self) private var app
    @Environment(\.openMoodleLink) private var openMoodleLink

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.lg) {
                header
                Divider().background(Color.textSecondary)
                Markdown(BulletinBodyRenderer.normalize(markdown))
                    .markdownTheme(.bulletin(accent: app.preferences.accentColor))
                    .markdownImageProvider(MoodleInlineImageProvider(images: images))
                    .markdownInlineImageProvider(MoodleTextImageProvider(images: images))
                    .environment(\.openURL, OpenURLAction { url in
                        files.forgetPendingOpen()
                        openMoodleLink(url)
                        return .handled
                    })
                    .frame(maxWidth: .infinity, alignment: .leading)
                footer
            }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.xxl)
            .padding(.bottom, 120)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.backgroundPrimary)
        .overlay(alignment: .bottomTrailing) {
            MoodleOpenCapsule(page: page) { files.forgetPendingOpen() }
                .padding(.trailing, TigerDuckTheme.Spacing.lg)
                .padding(.bottom, TigerDuckTheme.Spacing.xxl)
        }
        .moodleArticleChrome()
    }
}

struct MoodleInlineImages {
    var alts: [URL: String] = [:]
    let load: @MainActor (_ url: URL, _ maxPixelSize: Int) async -> CGImage?

    func spokenName(of url: URL) -> String {
        alts[url] ?? String(localized: "moodle_materials_image_label")
    }
}

private struct MoodleInlineImageProvider: ImageProvider {
    let images: MoodleInlineImages?

    func makeImage(url: URL?) -> some View {
        if let url, let images {
            MoodleInlineImage(url: url, images: images)
        }
    }
}

/// MarkdownUI draws an image that shares its paragraph with text through this provider, not
/// `ImageProvider`; its default would fetch the URL itself. One image that throws drops every
/// image of its paragraph, so a failure is a symbol.
private nonisolated struct MoodleTextImageProvider: InlineImageProvider {
    private static let maxPixelSize = 960
    private static let scale: CGFloat = 3

    let images: MoodleInlineImages?

    func image(with url: URL, label: String) async throws -> Image {
        guard let images, let image = await images.load(url, Self.maxPixelSize) else { return Image(systemName: "photo") }
        return Image(image, scale: Self.scale, label: Text(images.spokenName(of: url)))
    }
}

private struct MoodleInlineImage: View {
    let url: URL
    let images: MoodleInlineImages

    @Environment(\.displayScale) private var scale
    @Environment(\.openMoodleLink) private var openMoodleLink
    @State private var width: CGFloat = 0
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(image, scale: scale, label: Text(images.spokenName(of: url)))
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: CGFloat(image.width))
            } else if failed {
                Button {
                    openMoodleLink(url)
                } label: {
                    Label(String(localized: "moodle_materials_image_label"), systemImage: "photo")
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .task(id: width > 0) {
            guard width > 0, image == nil else { return }
            image = await images.load(url, Int((width * scale).rounded(.up)))
            failed = image == nil
        }
    }
}
