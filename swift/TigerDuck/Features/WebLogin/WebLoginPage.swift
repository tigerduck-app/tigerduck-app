import SwiftUI

/// `model`'s page: the scanner while it scans, the pairing for the student to judge, then how it
/// ended, each outcome with its own message and the one way on it offers.
struct WebLoginPage: View {
    let model: WebLoginModel
    let onClose: () -> Void
    @State private var showsTigerSync = false

    var body: some View {
        NavigationStack {
            Group {
                if model.step == .scanning {
                    WebLoginScannerView(model: model)
                } else {
                    decisionPage
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onClose) {
                        Label(String(localized: "action_close"), systemImage: "xmark")
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
            .navigationDestination(isPresented: $showsTigerSync) { CloudSyncSettingsView() }
        }
        .interactiveDismissDisabled(model.step.asking?.sending != nil)
    }

    private var decisionPage: some View {
        step
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.backgroundPrimary)
            .safeAreaInset(edge: .top) {
                if model.newerWaiting { newerRequestWaiting }
            }
            // The question is the page's own heading while it is asked.
            .navigationTitle(model.step.asking == nil ? String(localized: "web_login_scanner_title") : "")
            .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var step: some View {
        switch model.step {
        case .scanning:
            EmptyView()
        case .loading:
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                ProgressView().controlSize(.large)
                Text(String(localized: "web_login_loading"))
                    .font(.body)
                    .multilineTextAlignment(.center)
            }
            .padding(TigerDuckTheme.Spacing.xxl)
        case .asking(let asking):
            WebLoginAskingView(asking: asking, onApprove: model.approve, onDeny: model.deny)
        case .approved:
            WebLoginOutcomeView(icon: "checkmark.circle.fill", messageKey: "web_login_approved", primary: done)
        case .denied:
            WebLoginOutcomeView(icon: "hand.raised.fill", messageKey: "web_login_denied", primary: done)
        case .ended(let end):
            WebLoginOutcomeView(
                icon: "info.circle.fill", messageKey: end.messageKey, primary: done,
                secondary: model.fromScanner ? .init(titleKey: "web_login_scan_again", action: model.scanAgain) : nil
            )
        case .failed(let failure):
            WebLoginOutcomeView(
                icon: "exclamationmark.triangle.fill", messageKey: failure.messageKey,
                primary: .init(titleKey: "action_try_again", action: model.retry),
                secondary: .init(titleKey: "action_close", action: onClose)
            )
        case .notSignedIn:
            WebLoginOutcomeView(
                icon: "person.crop.circle.badge.exclamationmark", messageKey: "web_login_not_signed_in",
                primary: .init(titleKey: "web_login_tigersync_settings", action: openTigerSync),
                secondary: .init(titleKey: "action_close", action: onClose)
            )
        case .demo:
            WebLoginOutcomeView(icon: "info.circle.fill", messageKey: "web_login_demo", primary: done)
        }
    }

    private var done: WebLoginOutcomeView.Action { .init(titleKey: "action_done", action: onClose) }

    /// Settings' scanner opened this page over TigerSync's settings, which closing it shows again.
    private func openTigerSync() {
        if model.fromScanner { onClose() } else { showsTigerSync = true }
    }

    private var newerRequestWaiting: some View {
        Label(String(localized: "web_login_newer_request_waiting"), systemImage: "info.circle.fill")
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(TigerDuckTheme.Spacing.md)
            .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.md))
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.vertical, TigerDuckTheme.Spacing.sm)
            .background(Color.backgroundPrimary)
    }
}

/// How it ended: `messageKey` under `icon`, then `primary` and, when there is one, `secondary`.
struct WebLoginOutcomeView: View {
    struct Action {
        let titleKey: LocalizedStringResource
        let action: () -> Void
    }

    let icon: String
    let messageKey: LocalizedStringResource
    let primary: Action
    var secondary: Action?
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        ScrollView {
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                Image(systemName: icon)
                    .font(.system(size: iconSize))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(messageKey)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Button(action: primary.action) {
                    Text(primary.titleKey).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, TigerDuckTheme.Spacing.sm)
                if let secondary {
                    Button(action: secondary.action) {
                        Text(secondary.titleKey).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: 480)
            .padding(TigerDuckTheme.Spacing.xxl)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
    }
}
