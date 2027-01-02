import SwiftUI

struct PenPalsView: View {
    var embedded = false

    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @AccountDefault(.penPalRequestsWaiting) private var waiting
    @State private var pictures = PenPalPictures()
    @State private var pull = PullRefresh()
    @State private var dialogs = ShownPersonModel(store: .shared) { _, _, _ in nil }
    @State private var page: PenPalsPage?
    @State private var code: PenPalLinkModel?
    @State private var asksForStudentId = false
    @State private var linkToReset: PenPalLinkModel?
    @State private var leaving: Set<UUID> = []
    @State private var width: CGFloat = 402

    private let store = ImportedClassTableStore.shared
    private let order = PenPalsPageOrder.shared

    private var signIn: SignIn { app.authService.session.currentSignIn }
    private var isSignedIn: Bool { app.authService.hasStoredCredentials }
    private var isEnding: Bool { dialogs.penPal.asksToEnd || dialogs.penPal.isBusy }

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }

    private var content: some View {
        Group {
            if isSignedIn { list } else { loginRequired }
        }
        .background(Color.backgroundPrimary)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .pageHeading(
            String(localized: "feature_pen_pals"), phoneWidth: PenPalsToolbar.headingWidth(on: width, waiting: waiting.count)
        ) { Text("feature_pen_pals") }
        .toolbar {
            if isSignedIn {
                PenPalsToolbar(
                    pull: pull, waiting: waiting.count, width: width, open: { page = $0 },
                    showCode: { code = link() }, askForStudentId: { asksForStudentId = true },
                    resetLink: { linkToReset = link() }, link: link
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .linkedDestination($page, router: app.router, isSignedIn: isSignedIn) { link in
            guard case .penPals(let page) = link else { return nil }
            return .some(page)
        } page: { page in
            PenPalsPageView(page: page, signIn: signIn, pictures: pictures)
        }
        .environment(pictures)
        .penPalCode(model: $code, signIn: signIn)
        .toastHost()
        .modifier(PenPalLinkReset(model: $linkToReset))
        .modifier(PenPalByStudentId(isPresented: $asksForStudentId, signIn: signIn) { page = .requests })
        .modifier(ClassTablePersonDialogs(people: dialogs))
        .onChange(of: isEnding) { if !isEnding { withAnimation { leaving = [] } } }
        .task(id: signIn) { await pictures.connect(app.authService, for: signIn) }
        .task(id: signIn) { await PenPalRefresh.shared.refresh(for: signIn) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { SchoolRefresh.penPals(for: signIn) }
        }
        .onChange(of: signIn) {
            page = nil
            linkToReset = nil
        }
    }

    private var loginRequired: some View {
        ScrollView {
            LoginRequiredView(
                layout: .page, title: String(localized: "common_not_signed_in"),
                message: String(localized: "common_sign_in_required_feature"), onPrimary: { app.router.presentNTUSTLogin() }
            )
        }
    }

    private var list: some View {
        let penPals = order.penPals(in: store.people)
        return List {
            ForEach(penPals.filter { !leaving.contains($0.id) }) { person in
                if let penPal = person.penPal { row(person, penPal) }
            }
            .onMove { order.move(fromOffsets: $0, toOffset: $1, in: store.people, for: signIn) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, TigerDuckTheme.Spacing.sm, for: .scrollContent)
        .overlay {
            if penPals.isEmpty { EmptyStateView(icon: "person.2", title: String(localized: "pen_pal_list_empty")) }
        }
        .pullToRefresh(pull, hostsToast: false) { await PenPalRefresh.shared.refresh(for: signIn) }
    }

    private func row(_ person: ImportedPerson, _ penPal: ImportedPerson.PenPal) -> some View {
        PenPalRow(
            person: person, penPal: penPal, isPaused: person.isPausedPenPal(ownSyncOff: store.listsPenPalsAsPaused),
            policy: app.preferences.visualStylePolicy, open: { page = .penPal(person.id) },
            remove: { dialogs.startEndingPenPal(person) }
        )
        .moveDisabled(!leaving.isEmpty)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(
            top: 5, leading: TigerDuckTheme.Spacing.lg, bottom: 5, trailing: TigerDuckTheme.Spacing.lg
        ))
        .swipeActions {
            RowSwipeButton.delete(String(localized: "pen_pal_end")) {
                dialogs.startEndingPenPal(person)
                if dialogs.penPal.asksToEnd { leaving.insert(person.id) }
            }
        }
    }

    private func link() -> PenPalLinkModel {
        PenPalLinkModel(signIn: signIn, studentId: app.authService.storedStudentId)
    }
}

struct PenPalsToolbar: ToolbarContent {
    let pull: PullRefresh
    let waiting: Int
    let width: CGFloat
    let open: (PenPalsPage) -> Void
    let showCode: () -> Void
    let askForStudentId: () -> Void
    let resetLink: () -> Void
    let link: () -> PenPalLinkModel

    private var fitsRequestsButton: Bool { Self.fitsRequestsButton(on: width) }

    static func fitsRequestsButton(on width: CGFloat) -> Bool { width >= 390 }

    /// iOS 26 puts a bar's items further apart than the versions before and after it, and folds the ones that do not fit.
    static func headingWidth(on width: CGFloat, waiting: Int) -> CGFloat {
        let taken: CGFloat
        if #available(iOS 27, *) {
            taken = 232
        } else if #available(iOS 26, *) {
            taken = waiting > 0 && fitsRequestsButton(on: width) ? 320 : 264
        } else {
            taken = 232
        }
        return min(90, width - taken)
    }

    var body: some ToolbarContent {
        HeaderToolbarItem { SyncStatusDot(servers: [.backend], lastSynced: .hidden, pull: pull) }
        if waiting > 0, fitsRequestsButton {
            HeaderToolbarItem {
                HeaderIconButton(symbol: "tray", labelKey: "pen_pal_requests_title", hasDot: true) { open(.requests) }
                    .accessibilityValue(Text(waiting, format: .number))
            }
        }
        HeaderToolbarItem { AddPenPalMenu(showCode: showCode, askForStudentId: askForStudentId, link: link) }
        HeaderToolbarItem {
            HeaderMenuButton(hasDot: waiting > 0 && !fitsRequestsButton) {
                Button { open(.requests) } label: {
                    Label("pen_pal_requests_title", systemImage: "tray")
                    if waiting > 0, !fitsRequestsButton { Text(waiting, format: .number) }
                }
                Button { open(.blocked) } label: { Label("pen_pal_blocked_title", systemImage: "hand.raised") }
                Divider()
                Button(role: .destructive, action: resetLink) {
                    Label("pen_pal_link_reset", systemImage: "arrow.triangle.2.circlepath")
                }
                .destructiveTint()
            }
            .accessibilityValue(waiting > 0 && !fitsRequestsButton ? Text("pen_pal_requests_title") : Text(verbatim: ""))
        }
    }
}

/// The ways to a new pen pal.
private struct AddPenPalMenu: View {
    let showCode: () -> Void
    let askForStudentId: () -> Void
    let link: () -> PenPalLinkModel

    @Environment(\.requestClassTableImport) private var requestScan
    @Environment(\.showToast) private var showToast
    @State private var copies = 0
    @State private var failureKey: LocalizedStringResource?

    var body: some View {
        HeaderMenuButton(symbol: "person.badge.plus", accessibilityLabel: String(localized: "pen_pal_add_title")) {
            Button(action: showCode) { Label("pen_pal_my_code", systemImage: "qrcode") }
            Button(action: requestScan) { Label("action_scan", systemImage: "qrcode.viewfinder") }
            Button(action: askForStudentId) { Label("pen_pal_add_by_student_id", systemImage: "number") }
            Button(action: copy) { Label("pen_pal_link_copy", systemImage: "link") }
        }
        .sensoryFeedback(.success, trigger: copies)
        .penPalFailure($failureKey)
    }

    private func copy() {
        let model = link()
        Task {
            await model.load()
            guard model.signIn.isCurrent else { return }
            guard let link = model.linkToPaste else { return failureKey = model.failure?.titleKey }
            Pasteboard.copy(link)
            copies += 1
            showToast("pen_pal_link_copied")
        }
    }
}

/// Asks for a student ID and sends the request, then has the requests page show it.
struct PenPalByStudentId: ViewModifier {
    @Binding var isPresented: Bool
    let signIn: SignIn
    let sent: () -> Void

    @State private var studentId = ""
    @State private var failureKey: LocalizedStringResource?

    func body(content: Content) -> some View {
        content
            .alert(Text("pen_pal_add_by_student_id_title"), isPresented: $isPresented) {
                TextField(String(localized: "sign_in_student_id"), text: $studentId)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button(String(localized: "action_cancel"), role: .cancel) { studentId = "" }
                Button(String(localized: "action_send")) { send() }
            }
            .penPalFailure($failureKey)
    }

    private func send() {
        let typed = AuthService.normalizedStudentId(studentId)
        studentId = ""
        guard Self.isStudentId(typed) else { return failureKey = "pen_pal_student_id_invalid" }
        Task {
            switch await PenPalRequestStore.shared.ask(studentId: typed, for: signIn) {
            case .failed(.ownCode): failureKey = "pen_pal_student_id_own"
            case .failed(let refusal): failureKey = refusal.titleKey
            case .sent: if signIn.isCurrent { sent() }
            case .paired: break
            }
        }
    }

    static func isStudentId(_ text: String) -> Bool {
        text.wholeMatch(of: /[A-Z][0-9]{8}/) != nil
    }
}

extension View {
    func penPalFailure(_ failureKey: Binding<LocalizedStringResource?>) -> some View {
        alert(
            Text(failureKey.wrappedValue ?? "error_network_unavailable"),
            isPresented: Binding(get: { failureKey.wrappedValue != nil }, set: { if !$0 { failureKey.wrappedValue = nil } })
        ) {
            Button(String(localized: "action_got_it"), role: .cancel) {}
        }
    }
}
