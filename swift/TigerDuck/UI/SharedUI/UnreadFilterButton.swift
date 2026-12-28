import SwiftUI

#if os(iOS)
struct HeaderUnreadFilter: View {
    @Binding var unreadOnly: Bool
    let accessibilityLabel: String
    let markAllReadTitle: String
    /// Nil while nothing shown is unread.
    let markAllRead: (() -> Void)?

    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    var body: some View {
        Menu {
            Button(markAllReadTitle, systemImage: "checkmark.circle") { markAllRead?() }
                .disabled(markAllRead == nil)
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(unreadOnly ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .headerControlLabel()
        } primaryAction: {
            unreadOnly.toggle()
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(unreadOnly ? .isSelected : [])
        .accessibilityActions {
            if let markAllRead { Button(markAllReadTitle, action: markAllRead) }
        }
        .buttonStyle(.borderless)
        .headerCircle(tint: unreadOnly ? app?.preferences.accentColor ?? .accentColor : nil)
    }
}
#endif
