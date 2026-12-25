import SwiftUI

extension View {
    /// `sheet(item:)` for a sheet the page behind it can open again with another item, or open
    /// another sheet over. The item waits until the sheet before it has closed: one set while UIKit
    /// still dismisses a sheet opens at that sheet's height and closes with it.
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
    @State private var wanted: Item?
    @State private var shown: Item?
    @State private var openOrClosingID: Item.ID?
    #if canImport(UIKit)
    @Environment(\.hostWindow) private var hostWindow
    #endif

    func body(content: Content) -> some View {
        content
            .sheet(item: $shown, onDismiss: closed) { presented in
                sheet(item.flatMap { $0.id == presented.id ? $0 : nil } ?? presented)
            }
            .onChange(of: item?.id, initial: true) { _, id in
                wanted = item
                if openOrClosingID == nil, id != nil {
                    openOrClosingID = id
                    Task { await showItem() }
                } else if shown != nil, id != openOrClosingID {
                    shown = nil
                }
            }
    }

    private func closed() {
        if item?.id == openOrClosingID {
            wanted = nil
            item = nil
        } else {
            wanted = item
        }
        Task {
            await closingSheetIsGone()
            onDismiss?()
            await showItem()
        }
    }

    private func showItem() async {
        await closingSheetIsGone()
        shown = wanted
        openOrClosingID = wanted?.id
    }

    /// SwiftUI reports a sheet pulled away by a finger as dismissed at the release, half a second
    /// before UIKit has closed it.
    private func closingSheetIsGone() async {
        #if canImport(UIKit)
        await hostWindow.closingPresentationIsGone()
        #endif
    }
}
