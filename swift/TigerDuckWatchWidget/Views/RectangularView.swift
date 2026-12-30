import SwiftUI
import WidgetKit
import TigerDuckCore

struct RectangularView: View {
    let entry: NextClassEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let course = entry.current {
                Text(course.name)
                    .font(.headline)
                    .lineLimit(1)
                if !course.classroom.isEmpty {
                    WatchRoom(course: course, font: .title3)
                        .widgetAccentable()
                }
                if let span = entry.currentSpan {
                    ClassCountdown(span: span, tint: course.color)
                        .padding(.top, 4)
                }
            } else if let course = entry.next {
                WatchRoom(course: course, font: .title)
                    .widgetAccentable()
                HStack(spacing: 5) {
                    Text(entry.captioned(course.startHHmm))
                        .accessibilityLabel(entry.captioned(TimeRange.spoken(course.startHHmm, course.endHHmm) { entry.language.string($0) }))
                        .foregroundStyle(course.startInk)
                        .layoutPriority(1)
                    if !course.classroom.isEmpty {
                        Text(course.name)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            } else {
                Label(entry.noClassReason.label(in: entry.language), systemImage: entry.noClassReason.symbol)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}
