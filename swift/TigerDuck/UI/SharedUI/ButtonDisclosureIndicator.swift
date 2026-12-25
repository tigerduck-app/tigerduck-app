import SwiftUI

/// The chevron a `NavigationLink` row draws, for a button row that opens a page itself.
struct ButtonDisclosureIndicator: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Self.color)
            .accessibilityHidden(true)
    }

    #if os(macOS)
    private static let color = Color(nsColor: .tertiaryLabelColor)
    #else
    private static let color = Color(uiColor: .tertiaryLabel)
    #endif
}

struct AssignmentRowAccessory: View {
    var body: some View {
        #if os(macOS)
        Image(systemName: "arrow.up.right.square")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.textSecondary)
            .accessibilityHidden(true)
        #else
        ButtonDisclosureIndicator()
        #endif
    }
}
