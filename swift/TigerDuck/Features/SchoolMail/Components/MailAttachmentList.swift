#if os(iOS)
import SwiftUI

struct MailFileItem: Identifiable {
    let url: URL
    var id: URL { url }
}

struct MailAttachmentList: View {
    let parts: [MailBodyPart]
    let downloading: Set<String>
    let isRisky: (MailBodyPart) -> Bool
    let onOpen: (MailBodyPart) -> Void
    let onShare: (MailBodyPart) -> Void

    @Environment(AppEnvironment.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            Text(String(localized: "school_mail_attachments"))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
            ForEach(parts, id: \.section) { part in
                let risky = isRisky(part)
                HStack(spacing: TigerDuckTheme.Spacing.sm) {
                    Image(systemName: risky ? "exclamationmark.triangle.fill" : "doc")
                        .foregroundStyle(risky ? Color.schoolOrange : Color.textSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(part.filename ?? "attachment")
                            .font(TigerDuckTheme.Typography.body)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1)
                        if let size = part.size {
                            Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                                .font(TigerDuckTheme.Typography.caption)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if downloading.contains(part.section) {
                        ProgressView()
                    } else {
                        Button { onOpen(part) } label: { Image(systemName: "eye").frame(minWidth: 44).contentShape(TouchArea()) }
                            .accessibilityLabel(String(localized: "school_mail_open"))
                        Button { onShare(part) } label: { Image(systemName: "square.and.arrow.up").frame(minWidth: 44).contentShape(TouchArea()) }
                            .accessibilityLabel(String(localized: "school_mail_attachment_share"))
                    }
                }
                .buttonStyle(.borderless)
                .cardPadding()
                .presetCard(policy: app.preferences.visualStylePolicy)
            }
        }
    }
}
#endif
