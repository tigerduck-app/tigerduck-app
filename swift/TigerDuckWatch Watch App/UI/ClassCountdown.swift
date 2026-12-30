import SwiftUI
import TigerDuckCore
import WidgetKit

/// The system advances both views without a timeline reload:
/// https://developer.apple.com/documentation/widgetkit/displaying-dynamic-dates
struct ClassCountdown: View {
    let span: ClosedRange<Date>
    let tint: Color

    var body: some View {
        let real = AppClock.realTime(forApp: span)
        HStack(spacing: 8) {
            ProgressView(timerInterval: real, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(tint)
            .widgetAccentable()
            Text(widest)
                .hidden()
                .overlay(alignment: .trailing) {
                    Self.timer(real)
                        .multilineTextAlignment(.trailing)
                }
                .font(.footnote.weight(.semibold).monospacedDigit())
        }
    }

    static func timer(_ real: ClosedRange<Date>, pausedAt pause: Date? = nil) -> Text {
        Text(timerInterval: real, pauseTime: pause, countsDown: true, showsHours: true)
    }

    var widest: String {
        CountdownWidth.widest(seconds: Int(span.upperBound.timeIntervalSince(span.lowerBound)))
    }
}

extension WatchCourse {
    var color: Color { Color(hex: colorHex) ?? .accentColor }
}
