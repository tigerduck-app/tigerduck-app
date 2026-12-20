import SwiftUI

extension View {
    /// VoiceOver's expanded status for a button that shows or hides content. Below iOS 27 SwiftUI
    /// gives no element one, not even a `DisclosureGroup`
    /// (https://developer.apple.com/documentation/objectivec/nsobject-swift.class/accessibilityexpandedstatus),
    /// and iOS 27 gives one only to a disclosure's own button, so VoiceOver reads a UIKit stand-in
    /// labelled `label`. `insideDisclosure` leaves iOS 27's own status in place.
    @ViewBuilder
    func expandedStatus(
        _ isExpanded: Bool, label: String, insideDisclosure: Bool = false, action: @escaping () -> Void
    ) -> some View {
        #if os(iOS)
        if #available(iOS 27, *), insideDisclosure {
            self
        } else {
            accessibilityRepresentation { ExpandableElement(label: label, isExpanded: isExpanded, action: action) }
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// A button for VoiceOver with an expanded status. SwiftUI keeps the view in no window, so it
/// takes no touches.
private struct ExpandableElement: UIViewRepresentable {
    let label: String
    let isExpanded: Bool
    let action: () -> Void

    func makeUIView(context: Context) -> Element {
        let element = Element()
        element.isAccessibilityElement = true
        element.accessibilityTraits = .button
        return element
    }

    func updateUIView(_ element: Element, context: Context) {
        element.accessibilityLabel = label
        element.accessibilityExpandedStatus = isExpanded ? .expanded : .collapsed
        element.action = action
    }

    final class Element: UIView {
        var action: () -> Void = {}

        override func accessibilityActivate() -> Bool {
            action()
            return true
        }
    }
}
#endif
