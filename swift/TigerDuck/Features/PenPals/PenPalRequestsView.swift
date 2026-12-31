import SwiftUI

struct PenPalRequestsView: View {
    let signIn: SignIn

    @State private var reporting: PenPalRequestStore.Student?
    @State private var failureKey: LocalizedStringResource?
    @State private var pull = PullRefresh()
    @State private var hasRead = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private let store = PenPalRequestStore.shared

    var body: some View {
        let received = store.requests?.received ?? []
        let sent = store.requests?.sent ?? []
        List {
            if !received.isEmpty {
                Section(String(localized: "pen_pal_requests_received")) { ForEach(received) { receivedRow($0) } }
            }
            if !sent.isEmpty {
                Section(String(localized: "pen_pal_requests_sent")) { ForEach(sent) { sentRow($0) } }
            }
        }
        .overlay {
            if received.isEmpty, sent.isEmpty {
                if store.requests != nil {
                    EmptyStateView(icon: "tray", title: String(localized: "pen_pal_requests_empty"))
                } else if hasRead {
                    let reason = store.whyUnread(for: signIn)
                    EmptyStateView(
                        icon: reason == .needsSync ? "arrow.triangle.2.circlepath" : "wifi.slash", title: String(localized: reason.titleKey)
                    )
                } else {
                    ProgressView()
                }
            }
        }
        // SwiftUI reports no scroll phases for a list of the automatic style.
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .pageHeading(String(localized: "pen_pal_requests_title"))
        .toolbar { HeaderToolbarItem { SyncStatusDot(servers: [.backend], lastSynced: .hidden, pull: pull) } }
        .pullToRefresh(pull) { await store.load(for: signIn) }
        .task {
            await store.load(for: signIn)
            hasRead = true
        }
        .sheet(item: $reporting) { PenPalReportView(studentId: $0.studentId, name: $0.name, signIn: signIn) }
        .penPalFailure($failureKey)
    }

    private func receivedRow(_ request: PenPalRequestStore.Received) -> some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            HStack(spacing: TigerDuckTheme.Spacing.md) {
                PenPalAvatar(request.student)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: request.student.name ?? request.student.studentId).font(.headline)
                    if request.student.name != nil {
                        Text(verbatim: request.student.studentId).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: TigerDuckTheme.Spacing.sm)
                Group {
                    if request.withdrawn {
                        Text("pen_pal_request_withdrawn")
                    } else {
                        Text(verbatim: request.receivedAt.listDateString())
                            .accessibilityLabel(request.receivedAt.listDateString(spoken: true))
                    }
                }
                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                if request.withdrawn { withdrawnMenu(request) }
            }
            .accessibilityElement(children: request.withdrawn ? .contain : .combine)
            if !request.withdrawn { answers(request) }
        }
        .padding(.vertical, 4)
        .disabled(store.answering.contains(request.student.studentId))
    }

    private func answers(_ request: PenPalRequestStore.Received) -> some View {
        (typeSize.isAccessibilitySize ? typeSize.rowLayout : AnyLayout(HStackLayout(spacing: TigerDuckTheme.Spacing.sm))) {
            Button { act { await store.accept(request, for: signIn) } } label: {
                Text("pen_pal_accept").fontWeight(.semibold).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: AnswerShape.height).background(.tint, in: Capsule())
            }
            HStack(spacing: 0) {
                Button { act { await store.refuse(request, for: signIn) } } label: {
                    Text("pen_pal_refuse").frame(maxWidth: .infinity, minHeight: AnswerShape.height).contentShape(.rect)
                }
                Divider().frame(height: 20)
                Menu {
                    Button(role: .destructive) { act { await store.refuse(request, blocking: true, for: signIn) } } label: {
                        Label("pen_pal_refuse_and_block", systemImage: "hand.raised")
                    }
                    .destructiveTint()
                } label: {
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
                        .frame(width: AnswerShape.height, height: AnswerShape.height).contentShape(.rect)
                }
                .accessibilityLabel(Text("action_more_actions"))
            }
            .foregroundStyle(Color.primary)
            .background(AnswerShape.fill, in: Capsule())
            Button { reporting = request.student } label: { AnswerShape(symbol: "flag") }
                .accessibilityLabel(Text("pen_pal_report"))
        }
        .buttonStyle(.plain)
    }

    private func withdrawnMenu(_ request: PenPalRequestStore.Received) -> some View {
        Menu {
            Button { act { await store.refuse(request, for: signIn) } } label: { Label("pen_pal_request_clear", systemImage: "xmark") }
            Button { reporting = request.student } label: { Label("pen_pal_report", systemImage: "flag") }
            Button(role: .destructive) { act { await store.refuse(request, blocking: true, for: signIn) } } label: {
                Label("pen_pal_block", systemImage: "hand.raised")
            }
            .destructiveTint()
        } label: { AnswerShape(symbol: "ellipsis") }
            .accessibilityLabel(Text("action_more_actions"))
    }

    private func sentRow(_ request: PenPalRequestStore.Sent) -> some View {
        typeSize.rowLayout {
            PenPalAvatar(request.student)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: request.student.name ?? request.student.studentId)
                let studentId = request.student.name.map { _ in request.student.studentId + " · " } ?? ""
                Text(verbatim: studentId + request.sentAt.listDateString())
                    .accessibilityLabel(studentId + request.sentAt.listDateString(spoken: true))
                    .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)
            PenPalRowButton(titleKey: "pen_pal_request_withdraw") { act { await store.withdraw(request, for: signIn) } }
        }
        .disabled(store.answering.contains(request.student.studentId))
    }

    private func act(_ change: @escaping () async -> PenPalPairingFailure?) {
        Task { failureKey = await change()?.titleKey }
    }
}

private struct AnswerShape: View {
    static let height: CGFloat = 40
    static let fill = Color(uiColor: .tertiarySystemFill)

    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(Color.primary)
            .frame(width: Self.height, height: Self.height)
            .background(Self.fill, in: Circle())
    }
}

struct PenPalRowButton: View {
    let titleKey: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(titleKey) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
    }
}
