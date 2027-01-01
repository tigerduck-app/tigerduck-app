import WidgetKit
import SwiftUI

/// macOS has no Lock Screen widget families.
@main
struct TigerDuckWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NextClassWidget()
        WeekWidget()
        #if os(iOS)
        LibraryShortcutWidget()
        LibraryPassControl()
        AccessoryWidget()
        #endif
    }
}
