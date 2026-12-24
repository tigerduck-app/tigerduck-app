import SwiftUI

/// The one action a page or a card is there for, across its whole width.
struct PrimaryButton: View {
    let title: String
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LoadingButtonLabel(isLoading: isLoading) {
                Text(title).fontWeight(.semibold).frame(maxWidth: .infinity)
            }
        }
        .glassButtonStyle(prominent: true)
        .controlSize(.large)
        .accessibilityLabel(title)
    }
}
