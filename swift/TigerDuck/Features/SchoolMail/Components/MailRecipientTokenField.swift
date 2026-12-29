#if os(iOS)
import SwiftUI

nonisolated enum MailRecipientTokens {
    static func consume(_ typed: String) -> (finished: [String], remainder: String) {
        let pieces = MailAddress.splitTopLevel(typed) { character, current in
            character == "," || character == ";" || (character == " " && current.contains("@"))
        }
        return (pieces.dropLast().compactMap(trimmed), String(pieces.last?.drop { $0 == " " } ?? ""))
    }

    static func compose(_ tokens: [String], draft: String) -> String {
        (tokens + [draft.trimmingCharacters(in: .whitespaces)]).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func tokens(of value: String) -> [String] {
        MailAddress.splitTopLevel(value).compactMap(trimmed)
    }

    /// Stands before the text of a field that holds recipients: a field tells of a delete key only
    /// by its text getting shorter, and an empty one has nothing to lose.
    static let mark = "\u{200B}"

    /// A contact picked for a name typed in part takes its place.
    static func dropping(unfinished typed: String, from tokens: [String]) -> [String] {
        guard let typed = trimmed(typed), tokens.last == typed, MailRecipients.sendableAddress(typed) == nil else { return tokens }
        return tokens.dropLast()
    }

    enum Edit: Equatable { case text(String), removesLast }

    /// A sender picks the name a reply goes to, so one that reads as an address never stands alone.
    static func shownName(of token: String) -> String {
        guard let name = MailRecipients.sendableAddress(token)?.name?.mailNonEmpty, !name.precomposedStringWithCompatibilityMapping.contains("@") else { return token }
        return name
    }

    static func edit(_ typed: String, from draft: String, after tokens: [String]) -> Edit {
        typed.isEmpty && draft.isEmpty && !tokens.isEmpty ? .removesLast : .text(typed.replacingOccurrences(of: mark, with: ""))
    }

    private static func trimmed(_ token: String) -> String? {
        token.trimmingCharacters(in: .whitespaces).mailNonEmpty
    }
}

struct MailRecipientTokenField<Focus: Hashable>: View {
    let title: String
    @Binding var text: String
    let focus: FocusState<Focus?>.Binding
    let field: Focus
    let suggest: (String) -> [MailAddress]

    @State private var tokens: [String] = []
    @State private var draft = ""
    @State private var contacts = MailContactPicker()
    @ScaledMetric private var halfCapHeight: CGFloat = 6
    @Environment(\.hostWindow) private var hostWindow

    var body: some View {
        row
        let matches = focus.wrappedValue == field ? suggest(draft) : []
        if !matches.isEmpty { suggestions(matches) }
    }

    private var row: some View {
        MailComposeRow(title: title) {
            HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm) {
                FlowLayout(spacing: TigerDuckTheme.Spacing.xs, lineSpacing: 6) {
                    ForEach(Array(tokens.enumerated()), id: \.offset) { index, token in
                        recipient(token, at: index)
                    }
                    TextField("", text: typed)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused(focus, equals: field)
                        .onSubmit(finishDraft)
                        .frame(minWidth: 24)
                        .accessibilityLabel(title)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if focus.wrappedValue == field { contactButton } else { contactButton.hidden() }
            }
        }
        // SwiftUI runs a simultaneous tap on a view along with the menu inside it that was tapped.
        .background { Color.clear.contentShape(Rectangle()).simultaneousTapGesture { focus.wrappedValue = field } }
        .onAppear { load(text) }
        .onChange(of: text) { _, value in
            if value != MailRecipientTokens.compose(tokens, draft: draft) { load(value) }
        }
        .onChange(of: draft) { _, typed in
            let (finished, remainder) = MailRecipientTokens.consume(typed)
            if !finished.isEmpty || remainder != typed {
                tokens += finished
                draft = remainder
            }
            publish()
        }
        .onChange(of: focus.wrappedValue) { _, now in
            if now != field { finishDraft() }
        }
    }

    private func suggestions(_ matches: [MailAddress]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(matches, id: \.address) { address in
                Button { pick(address) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(highlighted(address.name ?? address.address))
                        if address.name != nil {
                            Text(highlighted(address.address))
                                .font(.subheadline)
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    .typesettingLanguage(MailRecipient.unhyphenatedLanguage)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, TigerDuckTheme.Spacing.sm)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("a11y_school_mail_recipient_suggestions"))
    }

    private func highlighted(_ text: String) -> AttributedString {
        var shown = AttributedString(text)
        let typed = draft.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, let match = shown.range(of: typed, options: [.caseInsensitive, .widthInsensitive]) {
            shown[match].inlinePresentationIntent = .stronglyEmphasized
        }
        return shown
    }

    private var typed: Binding<String> {
        Binding(get: { tokens.isEmpty ? draft : MailRecipientTokens.mark + draft }, set: { text in
            switch MailRecipientTokens.edit(text, from: draft, after: tokens) {
            case .text(let text): draft = text
            case .removesLast: remove(at: tokens.count - 1)
            }
        })
    }

    private var contactButton: some View {
        Button {
            let typed = draft
            finishDraft()
            contacts.present(over: hostWindow) { address in
                tokens = MailRecipientTokens.dropping(unfinished: typed, from: tokens)
                pick(address)
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.title)
                .foregroundStyle(Color.textPrimary)
                .contentShape(TouchArea())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "school_mail_add_contact"))
        .frame(height: 0)
        .alignmentGuide(.firstTextBaseline) { _ in halfCapHeight }
    }

    private func recipient(_ token: String, at index: Int) -> some View {
        let isValid = MailRecipients.sendableAddress(token) != nil
        let isLast = index == tokens.count - 1 && focus.wrappedValue != field
        return Menu {
            Section(token) {
                Button { edit(at: index) } label: { Label(String(localized: "school_mail_edit_recipient"), systemImage: "pencil") }
                    .tint(Color.textPrimary)
                Button(role: .destructive) { remove(at: index) } label: {
                    Label(String(localized: "action_remove"), systemImage: "minus.circle")
                }
                .tint(.red)
            }
        } label: {
            HStack(spacing: 2) {
                if !isValid { Image(systemName: "exclamationmark.circle.fill").font(.footnote) }
                Text(verbatim: MailRecipientTokens.shownName(of: token) + (isLast ? "" : ","))
                    .multilineTextAlignment(.leading)
                    .typesettingLanguage(MailRecipient.unhyphenatedLanguage)
            }
            .foregroundStyle(isValid ? AnyShapeStyle(.tint) : AnyShapeStyle(TigerDuckTheme.Tint.red))
        }
        .accessibilityLabel(isValid ? token : String(format: String(localized: "school_mail_invalid_recipients"), token))
    }

    private func load(_ value: String) {
        tokens = MailRecipientTokens.tokens(of: value)
        draft = ""
    }

    private func publish() {
        let composed = MailRecipientTokens.compose(tokens, draft: draft)
        if text != composed { text = composed }
    }

    private func finishDraft() {
        guard let token = draft.trimmingCharacters(in: .whitespaces).mailNonEmpty else { return }
        tokens.append(token)
        draft = ""
        publish()
    }

    private func pick(_ address: MailAddress) {
        tokens.append(MailRecipients.format(address))
        draft = ""
        publish()
        focus.wrappedValue = field
    }

    private func remove(at index: Int) {
        guard tokens.indices.contains(index) else { return }
        tokens.remove(at: index)
        publish()
    }

    private func edit(at index: Int) {
        finishDraft()
        guard tokens.indices.contains(index) else { return }
        draft = tokens.remove(at: index)
        publish()
        focus.wrappedValue = field
    }
}
#endif
