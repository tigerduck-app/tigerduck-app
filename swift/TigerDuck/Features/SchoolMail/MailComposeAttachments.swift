#if os(iOS)
import SwiftUI

/// The files of a mail being written: a tap shows one, the cross takes it out. Quick Look runs the
/// scripts of an HTML or SVG file, which a forwarded mail can bring, so those stay closed.
struct MailComposeAttachments: View {
    let viewModel: MailComposeViewModel

    @State private var previewURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(viewModel.attachments) { attachment in
                Divider()
                HStack(spacing: TigerDuckTheme.Spacing.md) {
                    if MailAttachmentRisk.neverRenderedInApp(filename: attachment.filename, contentType: attachment.mimeType) {
                        file(attachment).accessibilityElement(children: .combine)
                    } else {
                        Button { Task { previewURL = await viewModel.services.previewFile(of: attachment, for: viewModel.signIn) } } label: {
                            file(attachment).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button { viewModel.removeAttachment(attachment.id) } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                            .frame(minWidth: 28)
                            .contentShape(TouchArea())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel([String(localized: "action_remove"), attachment.filename].joined(separator: ", "))
                }
                .padding(.vertical, TigerDuckTheme.Spacing.sm)
            }
        }
        .filePreview($previewURL)
    }

    private func file(_ attachment: MailComposeViewModel.Attachment) -> some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            MailAttachmentThumbnail(attachment: attachment)
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.filename)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(attachment.data.count.fileSizeText)
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct MailAttachmentThumbnail: View {
    let attachment: MailComposeViewModel.Attachment

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 40
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: attachment.isImage ? "photo" : "doc")
                    .font(.title3)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .frame(width: side, height: side)
        .background(.fill.tertiary)
        .clipShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm, style: .continuous))
        .accessibilityHidden(true)
        .task(id: attachment.id) {
            guard attachment.isImage else { return }
            image = await MailComposeFiles.thumbnail(of: attachment.data, side: side * displayScale)
        }
    }
}
#endif
