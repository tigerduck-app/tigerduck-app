#if os(iOS)
import SwiftUI

struct MailComposeView: View {
    @State private var viewModel: MailComposeViewModel
    private let hold: MailSendHold

    @Environment(\.dismiss) private var dismiss
    @State private var asksAboutSubject = false
    @State private var attaching: MailAttachSource?
    @State private var pendingPicks = 0
    @State private var savesOnceAttached = false
    @State private var bodySelection: TextSelection?
    @State private var scroll = ScrollPosition()
    @State private var scansOnceInBody = false
    @FocusState private var focused: MailComposeField?

    init(viewModel: MailComposeViewModel, hold: MailSendHold? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.hold = hold ?? .shared
    }

    init(context: MailComposeContext, session: MailPageSession, folderRoles: [MailFolderRole: String], events: MailboxEvents) {
        let account = MailAccountManager.shared
        let sender = MailAddress(name: account.displayName, address: account.address ?? "")
        self.init(viewModel: MailComposeViewModel(context: context, session: session, sender: sender,
                                                  folderRoles: folderRoles, events: events))
    }

    init(context: MailComposeContext, session: MailPageSession, folderRoles: [MailFolderRole: String],
         onFolderRolesChanged: @escaping ([MailFolderRole: String]) -> Void, onSentCopyNotice: @escaping (String) -> Void) {
        let events = MailboxEvents()
        events.observe { event in
            if case let .folderRoles(roles) = event { onFolderRolesChanged(roles) }
            if case let .sentCopyNotice(notice) = event { onSentCopyNotice(notice) }
        }
        self.init(context: context, session: session, folderRoles: folderRoles, events: events)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let loadError = viewModel.loadError { MailComposeLoadFailure(message: loadError, viewModel: viewModel) }
                    MailComposeFields(viewModel: viewModel, focused: $focused)
                    editor
                    MailComposeAttachments(viewModel: viewModel)
                    if let error = viewModel.error {
                        Label(error, systemImage: "xmark.circle")
                            .font(.caption)
                            .foregroundStyle(TigerDuckTheme.Tint.red)
                            .padding(.vertical, TigerDuckTheme.Spacing.md)
                    }
                }
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            }
            .disabled(viewModel.isSending)
            .scrollPosition($scroll)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, alignment: .trailing) {
                if ![.to, .cc, .bcc].contains(focused) {
                    MailAttachMenu(source: $attaching, scanText: scanText)
                        .disabled(viewModel.isSending || savesOnceAttached)
                        .padding(TigerDuckTheme.Spacing.md)
                }
            }
            .modifier(MailAttachPresenter(source: $attaching, viewModel: viewModel, pendingPicks: $pendingPicks))
            .onChange(of: pendingPicks) { before, now in
                if now < before { withAnimation { scroll.scrollTo(edge: .bottom) } }
                if now == 0, savesOnceAttached {
                    savesOnceAttached = false
                    if viewModel.error == nil { save() }
                }
            }
            .navigationTitle(viewModel.subject.mailNonEmpty ?? title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    MailComposeCloseButton(viewModel: viewModel, hasChanges: hasChanges, savesOnceAttached: $savesOnceAttached,
                                           save: save, close: { dismiss() })
                }
                ToolbarItem(placement: .confirmationAction) { sendButton }
            }
            .alert(String(localized: "feature_school_mail"), isPresented: Binding(
                get: { viewModel.errorNeedsAcknowledging },
                set: { if !$0 { viewModel.acknowledgeError() } })
            ) {
                Button(String(localized: "action_got_it")) {}
            } message: {
                Text(viewModel.error ?? "")
            }
            // SwiftUI sets a focus state before UIKit makes the text view first responder.
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in
                guard scansOnceInBody, focused == .body else { return }
                scansOnceInBody = false
                Self.captureText()
            }
            .onChange(of: viewModel.shouldClose) { _, closes in
                if closes { dismiss() }
            }
            .onAppear { hold.composerAppeared(viewModel) }.onDisappear { hold.composerDisappeared(viewModel) }
            .task {
                await viewModel.prepare()
                startWriting()
            }
            .task { await viewModel.contacts.load() }
            .interactiveDismissDisabled(hasChanges || viewModel.isSending)
        }
    }

    // MARK: - Bar

    private var title: String {
        switch viewModel.mode {
        case .reply: String(localized: "school_mail_reply")
        case .replyAll: String(localized: "school_mail_reply_all")
        case .forward: String(localized: "school_mail_forward")
        case .new, .draft: String(localized: "school_mail_compose")
        }
    }

    private var hasChanges: Bool { viewModel.hasChanges || pendingPicks > 0 }

    private var sendButton: some View {
        Button {
            guard viewModel.readyToSend() else { return }
            if viewModel.subject.mailNonEmpty == nil { asksAboutSubject = true } else { send() }
        } label: {
            LoadingButtonLabel(isLoading: viewModel.isSending || savesOnceAttached) {
                if #available(iOS 26, *) {
                    Image(systemName: "arrow.up").fontWeight(.semibold)
                } else {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
            }
        }
        .modifier(ProminentGlass())
        .accessibilityLabel(String(localized: "school_mail_send"))
        .disabled(!viewModel.draft.hasRecipient || viewModel.isSending || viewModel.isLoading || pendingPicks > 0)
        .confirmationDialog(
            String(localized: "school_mail_empty_subject_title"), isPresented: $asksAboutSubject, titleVisibility: .visible
        ) {
            Button(String(localized: "school_mail_send"), action: send)
            Button(String(localized: "school_mail_keep_editing"), role: .cancel) {}
        }
    }

    private func save() {
        guard pendingPicks == 0 else { return savesOnceAttached = true }
        Task { if await viewModel.saveDraft() { dismiss() } }
    }

    private func send() {
        guard hold.hold(viewModel) else { return }
        dismiss()
    }

    // MARK: - Body

    private var editor: some View {
        TextEditor(text: $viewModel.body, selection: $bodySelection)
            .focused($focused, equals: .body)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 200)
            // A text view insets its text by 5 points on each side.
            .padding(.horizontal, -5)
            .padding(.top, TigerDuckTheme.Spacing.xs)
            .accessibilityLabel(String(localized: "school_mail_body"))
    }

    private func startWriting() {
        guard focused == nil, viewModel.loadError == nil else { return }
        switch viewModel.mode {
        case .reply, .replyAll:
            bodySelection = TextSelection(insertionPoint: viewModel.body.startIndex)
            focused = .body
        case .new where viewModel.to.isEmpty, .forward: focused = .to
        case .new, .draft: break
        }
    }

    private func scanText() {
        if focused == .body { return Self.captureText() }
        scansOnceInBody = true
        focused = .body
    }

    /// The text goes to the first responder.
    private static func captureText() {
        UIApplication.shared.sendAction(#selector(UIResponder.captureTextFromCamera(_:)), to: nil, from: nil, for: nil)
    }
}

private struct MailComposeCloseButton: View {
    let viewModel: MailComposeViewModel
    let hasChanges: Bool
    @Binding var savesOnceAttached: Bool
    let save: () -> Void
    let close: () -> Void

    @State private var asksAboutDraft = false

    var body: some View {
        Button {
            savesOnceAttached = false
            if hasChanges { asksAboutDraft = true } else { close() }
        } label: { Image(systemName: "xmark") }
            .tint(Color.textPrimary)
            .accessibilityLabel(String(localized: "action_close"))
            .disabled(viewModel.isSending)
            .confirmationDialog("", isPresented: $asksAboutDraft, titleVisibility: .hidden) {
                Button(String(localized: "school_mail_delete_draft"), role: .destructive) {
                    Task { if await viewModel.deleteDraft() { close() } }
                }
                if viewModel.mode == .draft {
                    Button(String(localized: "school_mail_discard_changes")) {
                        viewModel.discard()
                        close()
                    }
                }
                Button(String(localized: "school_mail_save_draft"), action: save)
                Button(String(localized: "school_mail_keep_editing"), role: .cancel) {}
            }
    }
}

private struct ProminentGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.buttonStyle(.glassProminent) } else { content }
    }
}
#endif
