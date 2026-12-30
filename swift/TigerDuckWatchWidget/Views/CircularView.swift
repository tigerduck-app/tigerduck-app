import SwiftUI
import WidgetKit

struct CircularView: View {
    let entry: NextClassEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let span = entry.currentSpan, let course = entry.current {
                ProgressView(timerInterval: AppClock.realTime(forApp: span), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
                .tint(course.color)
                .widgetAccentable()
            }
            label
                .padding(.horizontal, entry.currentSpan == nil ? 3 : 8)
                .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.spokenSummary)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private var label: some View {
        if let course = entry.current ?? entry.next {
            let lines = Self.lines(of: course)
            if lines.isCode {
                VStack(spacing: -3) {
                    Text(lines.texts[0])
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(lines.texts[1])
                        .font(.title3.bold())
                }
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            } else {
                Text(lines.texts.joined(separator: "\n"))
                    .font(.caption2.bold())
                    .lineLimit(max(2, lines.texts.count))
                    .minimumScaleFactor(0.4)
                    .multilineTextAlignment(.center)
            }
        } else {
            Image(systemName: entry.noClassReason.symbol)
                .font(.title3)
        }
    }

    /// `TR-310-1` as its building and number, so the number is never broken in two.
    static func lines(of course: WatchCourse) -> (texts: [String], isCode: Bool) {
        let rooms = CourseBlockRoom.split(course.classroom)
        guard let room = rooms.first else { return ([course.name], false) }
        guard rooms.count == 1, room.allSatisfy({ $0.isASCII && $0 != " " }), let dash = room.firstIndex(of: "-") else { return (rooms, false) }
        return ([String(room[..<dash]), String(room[room.index(after: dash)...])], true)
    }
}
