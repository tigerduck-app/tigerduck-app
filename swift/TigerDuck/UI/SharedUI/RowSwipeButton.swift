import SwiftUI

/// The destructive role makes a full swipe run only near the row's other edge, not half way across. The
/// system then closes the row up, so the caller takes the row out of its data at once.
struct RowSwipeButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    var isHardToUndo = false
    let action: () -> Void

    var body: some View {
        Button(role: isHardToUndo ? .destructive : nil, action: action) {
            Label { Text(title) } icon: { Image(systemName: systemImage).environment(\.symbolVariants, .none) }
                .labelStyle(.iconOnly)
        }
        .tint(tint)
    }
}

extension RowSwipeButton {
    static func delete(_ title: String, isHardToUndo: Bool = true, action: @escaping () -> Void) -> Self {
        RowSwipeButton(title: title, systemImage: "trash", tint: .red, isHardToUndo: isHardToUndo, action: action)
    }
}
