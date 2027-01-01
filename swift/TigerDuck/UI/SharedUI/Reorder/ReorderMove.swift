import SwiftUI

enum ReorderMove {
    static func moveDestination(
        in itemIDs: [String],
        draggedID: String,
        targetID: String
    ) -> (IndexSet, Int)? {
        guard let fromIndex = itemIDs.firstIndex(of: draggedID),
              let toIndex = itemIDs.firstIndex(of: targetID),
              fromIndex != toIndex else {
            return nil
        }

        let destination = toIndex > fromIndex ? toIndex + 1 : toIndex
        return (IndexSet(integer: fromIndex), destination)
    }

    @discardableResult
    static func move(
        _ draggedID: String,
        onto targetID: String,
        in itemIDs: [String],
        moveAction: (IndexSet, Int) -> Void
    ) -> Bool {
        guard let (fromOffsets, destination) = moveDestination(in: itemIDs, draggedID: draggedID, targetID: targetID) else {
            return false
        }
        moveAction(fromOffsets, destination)
        return true
    }

    static func step(
        _ id: String,
        by offset: Int,
        among shownIDs: [String],
        in itemIDs: [String],
        moveAction: (IndexSet, Int) -> Void
    ) -> (position: Int, count: Int)? {
        let shown = itemIDs.filter(shownIDs.contains)
        guard let from = shown.firstIndex(of: id), shown.indices.contains(from + offset) else { return nil }
        let isMoved = withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .smoothSpring) {
            move(id, onto: shown[from + offset], in: itemIDs, moveAction: moveAction)
        }
        guard isMoved else { return nil }
        return (from + offset + 1, shown.count)
    }
}

extension View {
    func reorderAccessibilityActions(
        _ id: String,
        shown shownIDs: [String],
        currentIDs: @escaping () -> [String],
        moveAction: @escaping (IndexSet, Int) -> Void,
        onPersist: @escaping () -> Void
    ) -> some View {
        let index = shownIDs.firstIndex(of: id)
        func step(_ offset: Int) {
            guard let landed = ReorderMove.step(
                id, by: offset, among: shownIDs, in: currentIDs(), moveAction: moveAction
            ) else { return }
            onPersist()
            var position = AttributedString(
                String(format: String(localized: "a11y_home_edit_position"), landed.position, landed.count)
            )
            // Other speech cannot interrupt a high-priority announcement (AccessibilityNotification.Announcement).
            position.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(position).post()
        }
        // SwiftUI hands VoiceOver these actions last first, so move up comes first in the Actions rotor.
        return accessibilityActions {
            if let index, index < shownIDs.count - 1 {
                Button(String(localized: "a11y_home_edit_move_down")) { step(1) }
            }
            if let index, index > 0 {
                Button(String(localized: "a11y_home_edit_move_up")) { step(-1) }
            }
        }
    }
}
