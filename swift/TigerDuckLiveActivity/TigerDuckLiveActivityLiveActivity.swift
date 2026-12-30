import ActivityKit
import SwiftUI
import TigerDuckCore
import WidgetKit

struct TigerDuckLiveActivityLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TigerDuckActivityAttributes.self) { context in
            LockScreenView(snapshot: context.state.snapshot, language: AppLanguageStore().read())
                .activityBackgroundTint(hexColor(context.state.snapshot.accentHex).opacity(0.12))
                .activitySystemActionForegroundColor(.primary)
                .widgetURL(context.state.snapshot.deepLink)
        } dynamicIsland: { context in
            let snapshot = context.state.snapshot
            let language = AppLanguageStore().read()
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(accentFill(snapshot))
                            .frame(width: 8, height: 8)
                        Text(statusLabel(for: snapshot.scenario, in: language))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        countdownLabel(snapshot, in: language)
                            .font(.footnote.monospacedDigit().bold())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedBottomView(snapshot: snapshot, language: language)
                }
            } compactLeading: {
                if let loc = snapshot.locationText, !loc.isEmpty {
                    Text(loc)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(snapshot.roomChanged == true ? changeInk(.dark) : hexColor(snapshot.accentHex))
                        .lineLimit(1)
                } else {
                    scenarioIcon(snapshot)
                }
            } compactTrailing: {
                countdownLabel(snapshot, in: language)
                    .font(.caption.monospacedDigit().bold())
                    .foregroundStyle(hexColor(snapshot.accentHex))
                    .frame(width: 60, alignment: .leading)
            } minimal: {
                scenarioIcon(snapshot)
            }
            .widgetURL(snapshot.deepLink)
            .keylineTint(hexColor(snapshot.accentHex))
        }
        .supplementalActivityFamilies([.small])
    }
}

struct LockScreenView: View {
    let snapshot: LiveActivitySnapshot
    let language: AppLanguage

    @Environment(\.activityFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if family == .small {
            SmallActivityView(snapshot: snapshot, language: language)
        } else {
            banner
        }
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 8) {
            // all the slack between them. Do not apply .fixedSize() to the timer or its
            // container: it breaks the widget reservation of Text(timerInterval:).
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(accentFill(snapshot))
                        .frame(width: 8, height: 8)
                    Text(statusLabel(for: snapshot.scenario, in: language))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                }

                Spacer(minLength: 12)

                countdownLabel(snapshot, in: language)
                    .font(.footnote.monospacedDigit().bold())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .multilineTextAlignment(.trailing)
            }
            .frame(maxWidth: .infinity)

            activityTitle(snapshot, on: colorScheme)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .truncationMode(.tail)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, alignment: .leading)

            AutoProgressBar(snapshot: snapshot)

            MetadataRowView(snapshot: snapshot, language: language)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appLanguage(language)
    }
}

private struct ExpandedBottomView: View {
    let snapshot: LiveActivitySnapshot
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            activityTitle(snapshot, on: .dark)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .truncationMode(.tail)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, alignment: .leading)

            AutoProgressBar(snapshot: snapshot)

            MetadataRowView(snapshot: snapshot, language: language)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .padding(.bottom, 4)
        .appLanguage(language)
    }
}

/// Live Activity views are snapshots: `ProgressView(value:)` redraws only on
/// each `Activity.update(...)`, and updating by push alone drains battery and
/// gets throttled, so the bar looks stuck. `ProgressView(timerInterval:countsDown:)`
/// hands the system a time interval that the OS interpolates inside the widget
/// extension with no CPU or push cost, the mechanism `Text(timerInterval:)` uses.
struct AutoProgressBar: View {
    let snapshot: LiveActivitySnapshot

    var body: some View {
        if let start = snapshot.progressStart,
           let target = snapshot.countdownTarget,
           start < target {
            // `ProgressView(timerInterval:)` interpolates against the real wall clock,
            // but snapshot dates are app-clock time (possibly fake), so translate the
            // endpoints to animate over the matching real-time span.
            ProgressView(timerInterval: AppClock.realTime(forApp: start...target), countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(snapshot.accentGradient?.tintStyle(color: hexColor) ?? AnyShapeStyle(hexColor(snapshot.accentHex)))
            .scaleEffect(x: 1, y: 1.2, anchor: .center)
            .padding(.vertical, 6)
        }
    }
}

private struct MetadataRowView: View {
    let snapshot: LiveActivitySnapshot
    let language: AppLanguage
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            switch snapshot.scenario {
            case .assignmentUrgent:
                HStack(spacing: 4) {
                    if !snapshot.subtitle.isEmpty {
                        Image(systemName: "text.book.closed.fill")
                        Text(snapshot.subtitle)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    if let ins = snapshot.instructor, !ins.isEmpty {
                        Image(systemName: "person.fill")
                        Text(ins)
                    }
                }

            case .inClass, .classPreparing:
                let hasLocation = snapshot.locationText?.isEmpty == false

                if hasLocation {
                    HStack(spacing: 4) {
                        if let loc = snapshot.locationText {
                            Image(systemName: "mappin.and.ellipse")
                            Text(loc)
                        }
                    }
                    .changed(snapshot.roomChanged == true, ink: changeInk(colorScheme))

                    Spacer(minLength: 8)
                }

                HStack(spacing: 4) {
                    if !snapshot.subtitle.isEmpty {
                        Image(systemName: "clock.fill")
                        classTime(snapshot.subtitle)
                    }
                }
                .changed(snapshot.timeChanged == true, ink: changeInk(colorScheme))

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    if let ins = snapshot.instructor, !ins.isEmpty {
                        Image(systemName: "person.fill")
                        Text(ins)
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }

    private func classTime(_ subtitle: String) -> Text {
        guard let times = TimeRange.times(ofLiveActivitySubtitle: subtitle) else { return Text(subtitle) }
        return Text(TimeRange.text(times.start, times.end))
            .accessibilityLabel(TimeRange.spoken(times.start, times.end) { language.string($0) })
    }
}

/// assignment about to be due; the countdown alone cannot. The full-colour
/// artwork is not accent-tinted and needs its fixed 20pt frame, or the widget
/// lays the asset-catalog image out at natural size and blows the slot open.
@ViewBuilder
private func scenarioIcon(_ snapshot: LiveActivitySnapshot) -> some View {
    switch snapshot.scenario {
    case .inClass:
        Image("AppLogo")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 20, height: 20)
    case .classPreparing, .assignmentUrgent:
        Image(systemName: iconName(for: snapshot.scenario))
            .foregroundStyle(hexColor(snapshot.accentHex))
    }
}

private func iconName(for scenario: LiveActivityScenarioKind) -> String {
    switch scenario {
    case .inClass: return "graduationcap.fill"
    case .classPreparing: return "clock.arrow.circlepath"
    case .assignmentUrgent: return "doc.text.fill"
    }
}

private func statusLabel(for scenario: LiveActivityScenarioKind, in language: AppLanguage) -> String {
    switch scenario {
    case .inClass: return language.string("live_activity_status_in_class_short")
    case .classPreparing: return language.string("live_activity_status_class_preparing")
    case .assignmentUrgent: return language.string("live_activity_status_assignment_short")
    }
}

@ViewBuilder
func countdownLabel(_ snapshot: LiveActivitySnapshot, in language: AppLanguage) -> some View {
    // Compare in app-clock space (fake time aware), but hand SwiftUI a
    // real-time range — `Text(timerInterval:)` ticks against the system
    // clock and would otherwise show ~a day off when fake time is set.
    if let target = snapshot.countdownTarget, target > AppClock.now() {
        Text(timerInterval: Date()...AppClock.realTime(forApp: target), countsDown: true)
            .appLanguage(language)
    } else {
        Text(terminalLabel(for: snapshot.scenario, in: language))
    }
}

/// The activity can outlive its target: an end push is the only remote
/// removal (ActivityKit has no expire-at-date API, and `staleDate` does not
/// dismiss; see `LiveActivityCoordinator`), and the local end timer and the
private func terminalLabel(for scenario: LiveActivityScenarioKind, in language: AppLanguage) -> String {
    switch scenario {
    case .inClass:
        return language.string("live_activity_countdown_done_in_class")
    case .classPreparing:
        return language.string("live_activity_countdown_done_class_preparing")
    case .assignmentUrgent:
        return language.string("live_activity_countdown_done_assignment_urgent")
    }
}

/// The app's change ink: a value the school changed for the day.
func changeInk(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? hexColor(0xFDBA74) : hexColor(0x7C2D12)
}

func activityTitle(_ snapshot: LiveActivitySnapshot, on scheme: ColorScheme) -> CourseName {
    let ink = AssessmentInk.hex(isAssessment: snapshot.assessment == true, onDark: scheme == .dark)
    return CourseName(snapshot.title, assessmentInk: ink.map { hexColor(Int($0)) })
}

private extension View {
    @ViewBuilder
    func changed(_ isChanged: Bool, ink: Color) -> some View {
        if isChanged {
            foregroundStyle(ink).fontWeight(.semibold)
        } else {
            self
        }
    }
}

private func accentFill(_ snapshot: LiveActivitySnapshot) -> AnyShapeStyle {
    snapshot.accentGradient?.shapeStyle(color: hexColor) ?? AnyShapeStyle(hexColor(snapshot.accentHex))
}

func hexColor(_ hex: Int) -> Color {
    let masked = UInt32(bitPattern: Int32(truncatingIfNeeded: hex)) & 0xFFFFFF
    let r = Double((masked >> 16) & 0xFF) / 255.0
    let g = Double((masked >> 8) & 0xFF) / 255.0
    let b = Double(masked & 0xFF) / 255.0
    return Color(red: r, green: g, blue: b)
}
