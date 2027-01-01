import SwiftUI

struct EditorCancelButton: View {
    let hasChanges: Bool
    let close: () -> Void
    @State private var asks = false

    var body: some View {
        Button(String(localized: "action_cancel")) {
            if hasChanges { asks = true } else { close() }
        }
        .confirmationDialog("", isPresented: $asks, titleVisibility: .hidden) {
            Button(String(localized: "action_discard_changes"), role: .destructive, action: close)
            Button(String(localized: "action_keep_editing"), role: .cancel) {}
        }
    }
}
