#if os(iOS)
import SwiftUI

struct MailComposeFields: View {
    @Bindable var viewModel: MailComposeViewModel
    let focused: FocusState<MailComposeField?>.Binding

    var body: some View {
        recipients(String(localized: "school_mail_to"), $viewModel.to, .to)
        if viewModel.showCcBcc {
            recipients(String(localized: "school_mail_cc"), $viewModel.cc, .cc)
            recipients(String(localized: "school_mail_bcc"), $viewModel.bcc, .bcc)
        } else {
            Button {
                viewModel.showCcBcc = true
                focused.wrappedValue = .cc
            } label: {
                MailComposeRow(title: [String(localized: "school_mail_cc"), String(localized: "school_mail_bcc")].joined(separator: "/")) {
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        MailComposeRow(title: String(localized: "school_mail_subject")) {
            TextField("", text: $viewModel.subject)
                .focused(focused, equals: .subject)
                .submitLabel(.next)
                .onSubmit { focused.wrappedValue = .body }
                .accessibilityLabel(String(localized: "school_mail_subject"))
        }
        .contentShape(Rectangle())
        .simultaneousTapGesture { focused.wrappedValue = .subject }
    }

    private func recipients(_ title: String, _ text: Binding<String>, _ field: MailComposeField) -> some View {
        MailRecipientTokenField(title: title, text: text, focus: focused, field: field, suggest: viewModel.recipientSuggestions(for:))
    }
}

struct MailComposeLoadFailure: View {
    let message: String
    let viewModel: MailComposeViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(TigerDuckTheme.Typography.caption)
                .foregroundStyle(TigerDuckTheme.Tint.red)
            Button(String(localized: "action_retry")) { Task { await viewModel.retryPrepare() } }
                .font(TigerDuckTheme.Typography.caption.weight(.semibold))
                .disabled(viewModel.isSending)
        }
        .padding(.vertical, TigerDuckTheme.Spacing.md)
    }
}

struct MailComposeRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.xs))
        layout {
            Text(String(format: String(localized: "school_mail_field_label"), title))
                .foregroundStyle(Color.textSecondary)
                .layoutPriority(1)
                .allowsHitTesting(false)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
        .frame(minHeight: 48)
        // In a button's label a bare divider stands upright.
        .overlay(alignment: .bottom) { VStack { Divider() } }
    }
}
#endif
