import SwiftUI
import WidgetKit
import TigerDuckCore

struct CornerView: View {
    let entry: NextClassEntry

    var body: some View {
        room
            .minimumScaleFactor(0.5)
            .widgetAccentable()
            .widgetCurvesContent()
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetLabel {
                if let span = entry.currentSpan, let course = entry.current {
                    ProgressView(timerInterval: AppClock.realTime(forApp: span), countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .tint(course.color)
                    .widgetAccentable()
                } else {
                    Text(timeText)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.spokenSummary)
    }

    @ViewBuilder
    private var room: some View {
        if let course = entry.current ?? entry.next {
            Text(course.roomOrName)
        } else {
            Image(systemName: entry.noClassReason.symbol)
        }
    }
    var timeText: String {
        if let c = entry.current { return c.endHHmm }
        if let n = entry.next { return entry.nextDay.inlineCaption(n.startHHmm, in: entry.language) }
        return entry.noClassReason.label(in: entry.language)
    }
}
