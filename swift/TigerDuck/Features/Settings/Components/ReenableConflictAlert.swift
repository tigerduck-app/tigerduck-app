import SwiftUI

struct ReenableConflictAlert: ViewModifier {
    let isActive: Bool
    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    func body(content: Content) -> some View {
        if let app {
            asking(content, app)
        } else {
            content
        }
    }

    private func asking(_ content: Content, _ app: AppEnvironment) -> some View {
        content.alert(
            String(localized: "sync_conflict_title"),
            isPresented: isActive ? app.conflicts.reenableAlertIsPresented : .constant(false)
        ) {
            Button(String(localized: "sync_conflict_use_server")) {
                app.conflicts.resolveReenableConflict(keepLocal: false)
            }
            Button(String(localized: "sync_conflict_use_local")) {
                app.conflicts.resolveReenableConflict(keepLocal: true)
            }
        } message: {
            Text(String(localized: "sync_conflict_reenable_message"))
            + Text("\n")
            + Text(app.conflicts.reenableConflict?.description ?? "")
        }
    }
}

extension View {
    func reenableConflictAlert(when isActive: Bool = true) -> some View {
        modifier(ReenableConflictAlert(isActive: isActive))
    }
}
