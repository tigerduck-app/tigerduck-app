#if os(iOS)
import Defaults
import SwiftUI
import UIKit

struct MailMessageHeader: View {
    let summary: MailSummary

    var body: some View {
        let sender = Self.senderLines(name: summary.fromName, address: summary.fromAddress)
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm) {
                Text(sender.primary ?? String(localized: "school_mail_no_sender"))
                    .font(TigerDuckTheme.Typography.headline)
                    .foregroundStyle(.tint)
                if summary.isExternal {
                    TintBadge(text: String(localized: "school_mail_external_badge"), tint: TigerDuckTheme.Tint.orange)
                }
                Spacer(minLength: 0)
                if let date = summary.date {
                    Text(date.fullDateTimeString)
                        .accessibilityLabel(date.spokenDateTime)
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            if let address = sender.secondary {
                Text(address)
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(Color.textSecondary)
                    .textSelection(.enabled)
            }
            Text(summary.subject?.mailNonEmpty ?? String(localized: "school_mail_no_subject"))
                .font(TigerDuckTheme.Typography.title)
                .foregroundStyle(Color.textPrimary)
            let own = MailAccountManager.shared.address
            let to = MailRecipient.parse(summary.to, ownAddress: own)
            let cc = MailRecipient.parse(summary.cc, ownAddress: own)
            if !to.isEmpty {
                MailRecipientRow(label: Self.fieldLabel("school_mail_details_to"), recipients: to)
            }
            if !cc.isEmpty {
                MailRecipientRow(label: Self.fieldLabel("school_mail_details_cc"), recipients: cc)
            }
        }
    }

    nonisolated static func senderLines(name: String?, address: String?) -> (primary: String?, secondary: String?) {
        let name = name?.mailNonEmpty
        let address = address?.mailNonEmpty
        guard let name else { return (address, nil) }
        return (name, address)
    }

    static func fieldLabel(_ key: String.LocalizationValue) -> String {
        String(format: String(localized: key), "").trimmingCharacters(in: .whitespaces)
    }
}

struct MailWarningBanners: View {
    let warnings: [MailWarning]

    var body: some View {
        ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
            WarningBanner(message: MailMessageBanners.text(for: warning))
        }
    }
}

struct MailMessageBanners: View {
    let viewModel: MailMessageViewModel

    var body: some View {
        MailWarningBanners(warnings: viewModel.warnings)
        if let blocked = viewModel.sanitized?.blockedRemoteImages, blocked > 0, viewModel.mode == .formatted {
            WarningBanner(
                message: String(localized: "school_mail_remote_images_blocked"),
                systemImage: "photo",
                actionTitle: String(localized: "school_mail_load_images"),
                action: { Task { await viewModel.loadImages() } }
            )
        }
        if viewModel.hasNothingRenderable {
            WarningBanner(message: String(localized: "school_mail_parse_failed"), systemImage: "doc.text.magnifyingglass")
        }
        if let error = viewModel.actionError {
            WarningBanner(message: error, systemImage: "xmark.octagon.fill")
        }
    }

    static func text(for warning: MailWarning) -> String {
        switch warning {
        case .externalSender(let address): appending(address, to: "school_mail_warning_external")
        case .displayNameMismatch(let address): appending(address, to: "school_mail_warning_display_name")
        case .passwordBait: String(localized: "school_mail_warning_password")
        case .riskyAttachment(let filename, _): String(format: String(localized: "school_mail_warning_attachment"), filename)
        case .mistypedRecipient: String(localized: "school_mail_bounce_warning")
        }
    }

    private static func appending(_ address: String, to key: String.LocalizationValue) -> String {
        let title = String(localized: key)
        guard let address = address.mailNonEmpty else { return title }
        return "\(title) \(address)"
    }
}

struct MailMessageContentView: View {
    let viewModel: MailMessageViewModel
    @Binding var webHeight: CGFloat
    @Binding var webLoaded: Bool
    @Binding var pendingLinkTarget: MailLinkTarget?
    let onImageTap: (String) -> Void
    @Default(.mailTextZoom) private var storedZoom
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17

    private var textZoom: Int { PageZoom.textSize.clamped(storedZoom) }

    var body: some View {
        content.loadingReveal()
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.detail == nil {
            switch viewModel.loadState {
            case .failed(let message):
                WarningBanner(message: message, systemImage: "exclamationmark.triangle",
                                  actionTitle: String(localized: "action_retry"),
                                  action: { Task { await viewModel.load() } })
            default:
                LoadingSkeleton.paragraphs
            }
        } else {
            switch viewModel.mode {
            case .formatted:
                if let linked = viewModel.linkedDocument, let html = viewModel.formattedHTML {
                    MailHTMLView(
                        html: html,
                        linkCount: linked.links.count,
                        inlineImages: viewModel.detail?.inlineImages ?? [:],
                        allowRemoteImages: viewModel.allowRemoteImages,
                        theme: viewModel.htmlTheme,
                        textZoom: textZoom,
                        contentHeight: $webHeight,
                        onLinkTap: { index in
                            if let target = viewModel.linkTarget(forIndex: index) { pendingLinkTarget = target }
                        },
                        onLoadedChange: { webLoaded = $0 },
                        onImageTap: onImageTap
                    )
                    .frame(height: webHeight)
                    .padding(.vertical, drawsWhitePage ? TigerDuckTheme.Spacing.lg : 0)
                    .background(drawsWhitePage ? Color.white : .clear)
                    .padding(.horizontal, -MailMessageView.sideInset)
                    if !webLoaded, !hasRendered {
                        LoadingSkeleton.paragraphs
                    }
                } else {
                    plainBody.revealsAfterLoading()
                }
            case .plain:
                plainBody.revealsAfterLoading()
            case .source:
                source
            }
        }
    }

    /// The web view keeps its last height while it renders the body again.
    private var hasRendered: Bool { webHeight > 1 }

    private var drawsWhitePage: Bool { viewModel.showsWhitePageOnBlack && hasRendered }

    @ViewBuilder
    private var source: some View {
        if let source = viewModel.source {
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
                CopyButton(text: source, toast: "school_mail_source_copied") {
                    Text(String(localized: "school_mail_copy_all")).contentShape(TouchArea())
                }
                    .font(.caption.weight(.semibold))
                GeometryReader { proxy in
                    MailSourceTextView(text: source, coveredHeight: proxy.safeAreaInsets.bottom)
                        .ignoresSafeArea(.container, edges: .bottom)
                }
            }
        } else if viewModel.sourceLoadFailed {
            WarningBanner(
                message: String(localized: "school_mail_source_failed"),
                systemImage: "exclamationmark.triangle",
                actionTitle: String(localized: "action_retry"),
                action: { Task { await viewModel.loadSource() } }
            )
        } else {
            LoadingSkeleton.paragraphs
        }
    }

    private var plainBody: some View {
        Text(viewModel.linkedPlainText)
            .font(.system(size: bodySize * CGFloat(textZoom) / 100))
            .foregroundStyle(Color.textPrimary)
            .textSelection(.enabled)
    }
}
#endif
