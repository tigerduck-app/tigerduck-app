import Defaults
import SwiftUI

/// On iOS the menu stays open on a tap, so the reader sees the text change size behind it.
struct TextSizeControl: View {
    @Default private var storedZoom: Int

    init(_ key: Defaults.Key<Int>) {
        _storedZoom = Default(key)
    }

    var body: some View {
        let zoom = PageZoom.textSize.clamped(storedZoom)
        let percent = PageZoom.text(zoom)
        ControlGroup {
            Button(String(localized: "text_size_smaller"), systemImage: "textformat.size.smaller") {
                PageZoom.textSize.smaller(than: zoom).map { storedZoom = $0 }
            }
            .disabled(PageZoom.textSize.smaller(than: zoom) == nil)
            // SwiftUI hands a menu item only its title's accessibility label, not the button's label or value.
            Button { storedZoom = PageZoom.standard } label: {
                Text(percent).accessibilityLabel(Text(verbatim: "\(String(localized: "text_size_reset")), \(percent)"))
            }
            Button(String(localized: "text_size_larger"), systemImage: "textformat.size.larger") {
                PageZoom.textSize.larger(than: zoom).map { storedZoom = $0 }
            }
            .disabled(PageZoom.textSize.larger(than: zoom) == nil)
        }
        #if os(iOS)
        .menuActionDismissBehavior(.disabled)
        #endif
    }
}
