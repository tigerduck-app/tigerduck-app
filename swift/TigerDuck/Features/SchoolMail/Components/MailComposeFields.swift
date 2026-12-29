#if os(iOS)
import SwiftUI

struct MailComposeFields: View {
    @Bindable var viewModel: MailComposeViewModel
    let focused: FocusState<MailComposeField?>.Binding

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            recipients(String(localized: "school_mail_to"), $viewModel.to, .to)
            recipients(viewModel.showCcBcc ? cc : "\(cc)/\(bcc)", $viewModel.cc, .cc)
            if viewModel.showCcBcc { recipients(bcc, $viewModel.bcc, .bcc) }
            subject
        }
        .onChange(of: focused.wrappedValue) { _, now in
            guard let now else { return }
            let shows = [.cc, .bcc].contains(now) || !viewModel.cc.isEmpty || !viewModel.bcc.isEmpty
            if shows != viewModel.showCcBcc { withAnimation(reduceMotion ? nil : .default) { viewModel.showCcBcc = shows } }
        }
    }

    private var cc: String { String(localized: "school_mail_cc") }
    private var bcc: String { String(localized: "school_mail_bcc") }

    private var subject: some View {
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
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.xs))
        layout {
            Text(String(format: String(localized: "school_mail_field_label"), title))
                .foregroundStyle(Color.textSecondary)
                .padding(.vertical, TigerDuckTheme.Spacing.sm)
                .frame(minHeight: 48)
                .layoutPriority(1)
                .allowsHitTesting(false)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, TigerDuckTheme.Spacing.sm)
        }
        .overlay(alignment: .bottom) { Divider() }
    }
}
#endif
