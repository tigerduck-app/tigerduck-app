import SwiftUI

/// The alerts of pairing, one at a time.
enum PenPalPrompt: Equatable {
    case confirm(PenPalStudent)
    case waiting(PenPalStudent)
    case failed(PenPalPairingFailure)

    enum Answer: Equatable {
        case invite, cancel
        case dismissed(PenPalPairingFailure)
        case syncSettingsClosed
    }

    var title: String {
        switch self {
        case .confirm: String(localized: "pen_pal_add_title")
        case .waiting: String(localized: "pen_pal_waiting_title")
        case .failed(let failure): String(localized: failure.titleKey)
        }
    }

    var message: String? {
        switch self {
        case .confirm(let student), .waiting(let student): student.label
        case .failed(let failure): failure == .ownCode ? ClassTableImportModel.Prompt.ownCode.message : nil
        }
    }
}

extension PenPalPairingFailure {
    var mayPassByItself: Bool { self == .tooManyTries || self == .unreachable }

    var titleKey: LocalizedStringResource {
        switch self {
        case .refused: "pen_pal_refused"
        case .codeGone: "pen_pal_code_gone"
        case .needsSync: "pen_pal_needs_sync"
        case .otherSyncOff: "pen_pal_other_sync_off"
        case .already: "pen_pal_already"
        case .limit: "pen_pal_limit"
        case .demo: "pen_pal_unavailable_demo"
        case .ownCode: "class_table_import_failed"
        case .tooManyTries: "pen_pal_code_too_many"
        case .unreachable: "error_network_unavailable"
        case .suspended: "pen_pal_suspended"
        case .blockedByMe: "pen_pal_blocked_by_me"
        case .requestLimit: "pen_pal_student_id_request_limit"
        case .requestUnavailable: "pen_pal_request_unavailable"
        case .unavailableInDemo: "demo_account_unavailable"
        }
    }
}

extension PenPalRequest.Step {
    var prompt: PenPalPrompt? {
        switch self {
        case .confirm(let owner): .confirm(owner)
        case .waiting(let owner): .waiting(owner)
        case .failed(let failure): .failed(failure)
        case .sent, .paired: nil
        }
    }
}

private struct PenPalPrompts: ViewModifier {
    let prompt: PenPalPrompt?
    let answer: (PenPalPrompt.Answer) -> Void
    @State private var shown: PenPalPrompt?
    @State private var movingUntil: ContinuousClock.Instant?
    @State private var showsSync = false

    func body(content: Content) -> some View {
        content
            .alert(shown?.title ?? "", isPresented: Binding(get: { shown != nil }, set: { if !$0 { show(nil) } }), presenting: shown) { prompt in
                buttons(prompt)
            } message: { prompt in
                if let message = prompt.message { Text(verbatim: message) }
            }
            .task(id: prompt) {
                // SwiftUI keeps an alert replaced in one update, clears the binding of one shown while
                // another is closing, and leaves up one closed while it appears. So the earlier one
                // closes first, and each step waits for the one before it to end.
                guard shown != prompt, await moved() else { return }
                if shown != nil {
                    show(nil)
                    guard prompt != nil, await moved() else { return }
                }
                show(prompt)
            }
            .sheet(isPresented: $showsSync, onDismiss: { answer(.syncSettingsClosed) }) {
                NavigationStack {
                    SettingsDestination.tigerSync.view
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(String(localized: "action_done")) { showsSync = false }
                            }
                        }
                }
                .settingsEnvironment()
            }
    }

    private func show(_ prompt: PenPalPrompt?) {
        shown = prompt
        movingUntil = .now + ClassTableImportModel.alertMoving
    }

    private func moved() async -> Bool {
        if let movingUntil { try? await AppClock.sleep(until: movingUntil) }
        return !Task.isCancelled
    }

    @ViewBuilder
    private func buttons(_ prompt: PenPalPrompt) -> some View {
        switch prompt {
        case .confirm:
            Button(String(localized: "action_cancel"), role: .cancel) { answer(.cancel) }
            Button(String(localized: "pen_pal_accept")) { answer(.invite) }
        case .waiting:
            Button(String(localized: "action_cancel"), role: .cancel) { answer(.cancel) }
        case .failed(.needsSync):
            Button(String(localized: "action_cancel"), role: .cancel) { answer(.dismissed(.needsSync)) }
            Button(String(localized: "action_go_to_settings")) { showsSync = true }
        case .failed(let failure):
            Button(String(localized: "action_got_it"), role: .cancel) { answer(.dismissed(failure)) }
        }
    }
}

extension View {
    func penPalPrompts(_ prompt: PenPalPrompt?, answer: @escaping (PenPalPrompt.Answer) -> Void) -> some View {
        modifier(PenPalPrompts(prompt: prompt, answer: answer))
    }

    /// `ended` is told the page that shows what the request became.
    func penPalRequestPrompts(_ model: ClassTableImportModel?, ended: @escaping (PenPalsPage?) -> Void) -> some View {
        let request = model?.pairing
        return penPalPrompts(request?.step?.prompt) { answer in
            switch answer {
            case .invite: Task { await request?.invite() }
            case .cancel, .dismissed: request?.cancel()
            // A newer code can have taken the place of the one the settings were opened for.
            case .syncSettingsClosed: if request?.step == .failed(.needsSync) { request?.cancel() }
            }
        }
        .onChange(of: request?.step) { _, step in
            guard step == .sent || step == .paired else { return }
            request?.cancel()
            model?.pairingEnded()
            ended(step == .sent ? .requests : nil)
        }
        .task(id: request?.step) {
            while case .waiting = request?.step, !Task.isCancelled {
                await request?.poll()
                try? await AppClock.sleep(until: ContinuousClock.now + .seconds(2))
            }
        }
    }
}
