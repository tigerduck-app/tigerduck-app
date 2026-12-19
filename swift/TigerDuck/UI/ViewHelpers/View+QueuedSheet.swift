import SwiftUI

extension View {
    /// `sheet(item:)` for a sheet the page behind it can open again with another item. The next
    /// item waits until the sheet before it has closed: one set while UIKit still dismisses the
    /// last sheet opens at full height, whatever the sheet's detent selection says.
    func queuedSheet<Item: Identifiable, Sheet: View>(
        item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Sheet
    ) -> some View {
        modifier(QueuedSheet(item: item, onDismiss: onDismiss, sheet: content))
    }
}

private struct QueuedSheet<Item: Identifiable, Sheet: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let sheet: (Item) -> Sheet
    @State private var shown: Item?
    @State private var openOrClosingID: Item.ID?

    func body(content: Content) -> some View {
        content
            .sheet(item: $shown, onDismiss: closed) { presented in
                sheet(item.flatMap { $0.id == presented.id ? $0 : nil } ?? presented)
            }
            .onChange(of: item?.id, initial: true) { _, id in
                if openOrClosingID == nil {
                    present(item)
                } else if shown != nil, id != openOrClosingID {
                    shown = nil
                }
            }
    }

    private func present(_ next: Item?) {
        shown = next
        openOrClosingID = next?.id
    }

    private func closed() {
        onDismiss?()
        if item?.id == openOrClosingID {
            item = nil
            openOrClosingID = nil
        } else {
            present(item)
        }
    }
}
