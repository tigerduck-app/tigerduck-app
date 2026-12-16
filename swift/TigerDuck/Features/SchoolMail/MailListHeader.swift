#if os(iOS)
import SwiftUI

struct MailTitleBar: View {
    let viewModel: MailListViewModel
    let isLoggedIn: Bool
    private let account = MailAccountManager.shared

    static var headerActionHeight: CGFloat { HeaderMenuButton<EmptyView>.height }

    var body: some View {
        PageTitleBar(String(localized: "feature_school_mail"), minHeight: Self.headerActionHeight) {
            if isLoggedIn {
                HStack(spacing: TigerDuckTheme.Spacing.lg) {
                    statusDot
                    headerActions
                }
            }
        }
    }

    private var statusDot: some View {
        SyncStatusDot(
            status: viewModel.serverStatus,
            label: String(localized: "feature_school_mail"),
            icon: "envelope.fill",
            text: viewModel.statusText,
            isLoading: viewModel.isSyncing,
            lastSynced: .at(viewModel.syncedAt)
        )
    }

    @ViewBuilder
    private var headerActions: some View {
        TitleBarUnreadFilter(
            unreadOnly: Binding(get: { viewModel.unreadOnly }, set: { viewModel.unreadOnly = $0 }),
            accessibilityLabel: String(localized: "school_mail_unread_only"),
            markAllReadTitle: String(localized: "school_mail_mark_all_read"),
            markAllRead: viewModel.displayedRows.contains { !$0.summary.isSeen } ? {
                let signIn = viewModel.account.currentSignIn
                Task { await viewModel.markAllRead(for: signIn) }
            } : nil
        )
        PageMenuButton(page: .mail) {
            Section {
                PageMenuToggle(row: .mailNotifications, isOn: MailNotificationSettingsView.notificationsBinding(for: account))
                    .disabled(!MailNotificationSettingsView.notificationsToggleIsEnabled(
                        isLoggedIn: account.isLoggedIn, authFailed: account.authFailed))
            }
            Section { PageSettingsButton() }
        }
    }
}

struct MailComposeButton: View {
    let accentColor: Color
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var glyphLift: CGFloat = 2
    private static let size: CGFloat = 56

    var body: some View {
        Button(action: action) {
            let glyph = Image(systemName: "square.and.pencil")
                .font(.title2)
                // Optical centring, keep it: `square.and.pencil` draws its rounded square below
                // the centre of its box (the pencil takes the room above). Already centred on x.
                .offset(y: -glyphLift)
                .frame(width: Self.size, height: Self.size)
                .contentShape(.circle)
            if #available(iOS 26, *) {
                glyph.foregroundStyle(.white)
                    .glassEffect(.regular.tint(accentColor).interactive(), in: .circle)
            } else {
                glyph.foregroundStyle(accentColor)
                    .background(.regularMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "school_mail_compose"))
        .accessibilityShowsLargeContentViewer {
            Label(String(localized: "school_mail_compose"), systemImage: "square.and.pencil")
        }
        .padding(.trailing, TigerDuckTheme.Spacing.lg)
        .padding(.bottom, TigerDuckTheme.Spacing.sm)
    }
}

#if DEBUG
struct MailDeveloperServerBanner: View {
    var body: some View {
        let config = MailServerConfig.effective
        Group {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Developer server override — not your school mail")
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(Color.textPrimary)
                    Text("@\(config.addressDomain) · IMAP \(config.imapHost):\(config.imapPort) · SMTP \(config.smtpHost):\(config.smtpPort)")
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(Color.textSecondary)
                }
            } icon: {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .foregroundStyle(Color.orange)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(TigerDuckTheme.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: TigerDuckTheme.Spacing.md, style: .continuous)
                    .fill(Color.orange.opacity(0.12))
            )
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.sm)
        }
    }
}
#endif
#endif
