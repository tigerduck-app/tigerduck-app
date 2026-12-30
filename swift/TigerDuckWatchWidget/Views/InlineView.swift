import SwiftUI
import WidgetKit
import TigerDuckCore

struct InlineView: View {
    let entry: NextClassEntry

    var body: some View {
        content
            .widgetAccentable()
            .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private var content: some View {
        if entry.current == nil, entry.next == nil {
            Label(text, systemImage: entry.noClassReason.symbol)
        } else {
            Text(text)
        }
    }

    var text: String {
        if let c = entry.current {
            return c.roomOrName
        } else if let n = entry.next {
            return "\(n.roomOrName) · \(entry.nextDay.inlineCaption(n.startHHmm, in: entry.language))"
        } else {
            return entry.noClassReason.label(in: entry.language)
        }
    }
}
