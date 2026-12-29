#if os(iOS)
import SwiftUI

/// A message above its row's long-press menu. Looking at it leaves the message unread.
struct MailMessagePeek: View {
    @State var viewModel: MailMessageViewModel

    @Environment(\.colorScheme) private var colorScheme
    @State private var webHeight: CGFloat = 1
    @State private var webLoaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.lg) {
                if let summary = viewModel.summary { MailMessageHeader(summary: summary) }
                MailWarningBanners(warnings: viewModel.warnings)
                if !viewModel.showsWhitePageOnBlack { Divider() }
                if !viewModel.hasNothingRenderable {
                    MailMessageContentView(viewModel: viewModel, webHeight: $webHeight, webLoaded: $webLoaded,
                                           pendingLinkTarget: .constant(nil), onImageTap: { _ in })
                }
            }
            .padding(.horizontal, MailMessageView.sideInset)
            .padding(.vertical, TigerDuckTheme.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(Color.adaptive(light: .white, dark: .black))
        .onChange(of: colorScheme, initial: true) { _, scheme in viewModel.appearsLight = scheme == .light }
        .task { await viewModel.load(marksRead: false) }
    }
}
#endif
