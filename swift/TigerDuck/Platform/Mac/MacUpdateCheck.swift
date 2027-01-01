#if os(macOS)
import SwiftUI

private struct MacUpdatePrompt: ViewModifier {
    @Environment(AppEnvironment.self) private var app

    func body(content: Content) -> some View {
        let coordinator = app.updateNotifyCoordinator
        let notice = coordinator.pendingUpdate.map(ManualCheckResult.offered) ?? coordinator.lastManualCheckResult
        return content.alert(
            notice?.title ?? "",
            isPresented: Binding(
                get: { notice != nil },
                set: { presented in
                    guard !presented else { return }
                    coordinator.pendingUpdate = nil
                    coordinator.lastManualCheckResult = nil
                }
            ),
            presenting: notice
        ) { notice in
            switch notice {
            case .offered:
                Button(String(localized: "update_action_update_now")) {
                    coordinator.handleUpdatePromptAction(.updateNow)
                }
                Button(String(localized: "update_action_later"), role: .cancel) {
                    coordinator.handleUpdatePromptAction(.later)
                }
                Button(String(localized: "update_action_skip_version")) {
                    coordinator.handleUpdatePromptAction(.skipThisVersion)
                }
            case .upToDate, .failed:
                Button(String(localized: "action_got_it"), role: .cancel) {}
            }
        } message: { notice in
            Text(notice.message)
        }
    }
}

struct MacCheckForUpdatesCommand: View {
    let coordinator: UpdateNotifyCoordinator

    var body: some View {
        Button(String(localized: "settings_check_for_updates") + "…") {
            Task { await coordinator.checkManually() }
        }
        .disabled(coordinator.isCheckingForUpdate)
    }
}

extension View {
    func macUpdatePrompt() -> some View {
        modifier(MacUpdatePrompt())
    }
}
#endif
