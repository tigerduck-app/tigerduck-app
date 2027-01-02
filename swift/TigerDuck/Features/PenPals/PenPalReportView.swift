import SwiftUI

struct PenPalReportView: View {
    let studentId: String
    let name: String?
    let signIn: SignIn
    var store: PenPalRequestStore = .shared

    @Environment(\.dismiss) private var dismiss
    @State private var reason = PenPalRequestStore.ReportReason.harassment
    @State private var details = ""
    @State private var blocks = true
    @State private var isSending = false
    @State private var isSent = false
    @State private var failureKey: LocalizedStringResource?
    @State private var detailsFrame = CGRect.zero
    @FocusState private var isWriting: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let name {
                        LabeledContent { Text(verbatim: studentId) } label: { Text(verbatim: name) }
                    } else {
                        Text(verbatim: studentId)
                    }
                }
                Picker(selection: $reason) {
                    ForEach(PenPalRequestStore.ReportReason.allCases, id: \.self) { Text($0.nameKey) }
                } label: { Text("pen_pal_report_reason") }
                    .pickerStyle(.inline)
                Section(String(localized: "pen_pal_report_details")) {
                    TextField(String(localized: "pen_pal_report_details_hint"), text: $details, axis: .vertical)
                        .lineLimit(4...8)
                        .focused($isWriting)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { detailsFrame = $0 }
                        .onChange(of: details) { _, typed in
                            let kept = PenPalRequestStore.Report.limited(typed)
                            if kept != typed { details = kept }
                        }
                }
                Section {
                    Toggle(String(localized: "pen_pal_report_block"), isOn: $blocks)
                } footer: {
                    Text("pen_pal_report_footer")
                }
            }
            .disabled(isSending)
            .scrollDismissesKeyboard(.interactively)
            .gesture(PassingTap { if !detailsFrame.contains($0) { isWriting = false } })
            .navigationTitle(String(localized: "pen_pal_report"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    EditorCancelButton(hasChanges: hasChanges) { dismiss() }.disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "action_send")) { send() }.disabled(isSending)
                }
            }
        }
        .interactiveDismissDisabled(isSending || hasChanges)
        .penPalFailure($failureKey)
        .alert(Text("pen_pal_report_sent"), isPresented: $isSent) {
            Button(String(localized: "action_got_it")) { dismiss() }
        }
    }

    private var hasChanges: Bool { reason != .harassment || !details.isEmpty || !blocks }

    private func send() {
        guard !isSending else { return }
        isSending = true
        let report = PenPalRequestStore.Report(
            studentId: studentId, reason: reason, details: details.trimmingCharacters(in: .whitespacesAndNewlines), block: blocks
        )
        Task {
            let refusal = signIn.isDemo ? .unavailableInDemo : await store.report(report, for: signIn)
            isSending = false
            if let refusal { failureKey = refusal.titleKey } else { isSent = true }
        }
    }
}

/// Hands its action where on the screen a tap was, and leaves the tap to the row under it, which a
/// SwiftUI tap gesture over a form takes it from.
private struct PassingTap: UIGestureRecognizerRepresentable {
    let action: (CGPoint) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer()
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        return tap
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        action(context.converter.location(in: .global))
    }
}

private extension PenPalRequestStore.ReportReason {
    var nameKey: LocalizedStringResource {
        switch self {
        case .harassment: "pen_pal_report_harassment"
        case .impersonation: "pen_pal_report_impersonation"
        case .other: "pen_pal_report_other"
        }
    }
}
