import SwiftUI
import TigerDuckCore

struct CourseDetailRoomAndTime: View {
    let course: CourseStore.Course
    let times: (start: String, end: String)?
    let weekday: Int?
    let periods: [String]?
    let meeting: CourseTimeSlot?
    let policy: VisualStylePolicy

    var body: some View {
        let time = Self.time(of: course, times: times, weekday: weekday, meeting: meeting)
        EmphasisCards {
            LocationCard(
                label: String(localized: "course_detail_location_label"),
                location: location,
                isChanged: meeting?.hasChangedRoom == true,
                policy: policy
            )
            EmphasisCard(
                label: String(localized: "course_detail_time_label"),
                value: time.text,
                spokenValue: time.spoken,
                isChanged: time.isChanged,
                policy: policy
            )
        }
    }

    static func time(
        of course: CourseStore.Course, times: (start: String, end: String)?, weekday: Int?, meeting: CourseTimeSlot?
    ) -> (text: String, spoken: String, isChanged: Bool) {
        if meeting?.isCancelled == true {
            let cancelled = String(localized: "course_card_cancelled")
            return (cancelled, cancelled, true)
        }
        if let meeting, meeting.hasChangedTime {
            let start = meeting.start.timeString, end = meeting.end.timeString
            return (TimeRange.text(start, end), TimeRange.spoken(start, end), true)
        }
        guard let shown = times ?? weekday.flatMap({ course.times(for: $0) }) else { return ("—", "—", false) }
        return (TimeRange.text(shown.start, shown.end), TimeRange.spoken(shown.start, shown.end), false)
    }

    private var location: String {
        if let meeting, meeting.hasChangedRoom { return meeting.room }
        return Self.classroom(of: course, weekday: weekday, periods: periods)
    }

    static func classroom(of course: CourseStore.Course, weekday: Int?, periods: [String]?) -> String {
        guard let weekday else { return CourseStore.Course.dedup(course.classroom) }
        guard let periods, !periods.isEmpty else { return course.classroom(for: weekday) }
        return course.classroom(weekday: weekday, periods: periods)
    }

}

struct CourseDetailInfoRows: View {
    let course: CourseStore.Course

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            CopyableDetailRow.instructor(course.instructor)
            CopyableDetailRow.code(course.courseNo)
            if !course.dimension.isEmpty {
                DetailInfoRow(
                    label: String(localized: "course_detail_dimension_label"),
                    value: course.dimension
                )
            }
            if let duration = durationText {
                DetailInfoRow(
                    label: String(localized: "course_detail_duration_label"),
                    value: duration
                )
            }
            if let requireOption = Self.requireOptionText(course.requireOption) {
                DetailInfoRow(
                    label: String(localized: "course_detail_require_option_label"),
                    value: requireOption
                )
            }
            DetailInfoRow(
                label: String(localized: "course_detail_credits_label"),
                value: course.credits.creditsText
            )
            DetailInfoRow(
                label: String(localized: "course_detail_enrollment_label"),
                value: "\(course.enrolledCount) / \(course.maxCount)"
            )
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var durationText: String? {
        switch course.allYear.uppercased() {
        case "F": return String(localized: "course_detail_duration_full_year")
        case "H": return String(localized: "course_detail_duration_one_semester")
        default: return nil
        }
    }

    static func requireOptionText(_ requireOption: String) -> String? {
        switch requireOption.uppercased() {
        case "R": return String(localized: "course_detail_require_option_required")
        case "E": return String(localized: "course_detail_require_option_elective")
        default: return nil
        }
    }
}

struct EmphasisCards<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat?

    private static var aboveFollowingRows: Double { 1 }

    var body: some View {
        let layout = dynamicTypeSize.stacksEmphasisCards
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.md))
            : AnyLayout(HStackLayout(spacing: TigerDuckTheme.Spacing.md))
        layout { content }
            .environment(\.emphasisCardsWidth, width)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .zIndex(Self.aboveFollowingRows)
    }
}

extension EnvironmentValues {
    /// The width the emphasis cards share, which an open location card spans.
    @Entry var emphasisCardsWidth: CGFloat? = nil
}

extension DynamicTypeSize {
    var stacksEmphasisCards: Bool { isAccessibilitySize }
}

struct EmphasisCard: View {
    let label: String
    let value: String
    var spokenValue: String? = nil
    var isChanged = false
    /// The whole value wrapped at full size, where it otherwise takes one line that shrinks to fit.
    var showsWhole = false
    /// Holds the one-line value this wide, so it stays in place while its card grows.
    var lineWidth: CGFloat? = nil
    let policy: VisualStylePolicy

    static let valueFont = Font.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            Text(label)
                .font(TigerDuckTheme.Typography.caption)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack(alignment: .leading) {
                Self.fullSizeLine
                if showsWhole {
                    valueText
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                } else {
                    valueText
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .allowsTightening(true)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: lineWidth ?? .infinity)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(TigerDuckTheme.Spacing.md)
        .clipShape(.rect(cornerRadius: TigerDuckTheme.CornerRadius.lg))
        .presetCard(policy: policy)
    }

    private static var fullSizeLine: some View { Text(verbatim: " ").font(valueFont).hidden() }

    private var valueText: some View {
        Text(value)
            .accessibilityLabel(spokenValue ?? value)
            .font(Self.valueFont)
            .foregroundStyle(isChanged ? Color.changeInk : Color.textPrimary)
    }
}

/// A tap or a held press copies the location and, when it does not fit on one line, opens the
/// card under a `locationCardHost()` to show all of it: across the row over the time card, or,
/// where the cards stack, taller in place, pushing the time card down.
struct LocationCard: View {
    let label: String
    let location: String
    var isChanged = false
    let policy: VisualStylePolicy

    @Environment(LocationCardExpansion.self) private var expansion: LocationCardExpansion?
    @Environment(\.emphasisCardsWidth) private var rowWidth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slot: CGSize = .zero
    @State private var oneLineWidth: CGFloat = 0

    var body: some View {
        if dynamicTypeSize.stacksEmphasisCards {
            card.background { oneLineMeasure }
        } else {
            EmphasisCard(label: label, value: shown.isEmpty ? "—" : shown, isChanged: isChanged, policy: policy)
                .hidden()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { slot = $0 }
                .background { oneLineMeasure }
                .overlay(alignment: .topLeading) { card }
                .zIndex(Self.overTheTimeCard)
        }
    }

    private static let overTheTimeCard: Double = 1

    private var card: some View {
        CopyableValue(
            text: location, label: label, hint: "class_table_copy_location", toast: "class_table_location_copied",
            tap: tapped, holdDelay: .milliseconds(450)
        ) { value in
            EmphasisCard(
                label: label, value: value, isChanged: isChanged, showsWhole: isOpen, lineWidth: lineWidth, policy: policy
            )
            .frame(width: isOpen ? rowWidth : nil)
            .fixedSize(horizontal: false, vertical: isOpen)
            .background(Color.backgroundPrimary, in: .rect(cornerRadius: TigerDuckTheme.CornerRadius.lg))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(LocationCardExpansion.space)) } action: { frame in
                expansion?.cardMoved(
                    to: frame, overhang: dynamicTypeSize.stacksEmphasisCards ? 0 : max(0, frame.height - slot.height)
                )
            }
        }
        .animation(reduceMotion ? nil : .smoothSpring, value: isOpen)
    }

    private var oneLineMeasure: some View {
        Text(shown).font(EmphasisCard.valueFont).fixedSize().hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { oneLineWidth = $0 }
    }

    private var shown: String { location.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var restingWidth: CGFloat? {
        dynamicTypeSize.stacksEmphasisCards ? rowWidth : (slot.width > 0 ? slot.width : nil)
    }

    private var lineWidth: CGFloat? { restingWidth.map { $0 - 2 * TigerDuckTheme.Spacing.md } }

    private var isCut: Bool {
        shown.contains(where: \.isNewline) || oneLineWidth > (lineWidth ?? .infinity) + 0.5
    }

    /// VoiceOver reads the whole location, so with it on the card only copies.
    private var isOpen: Bool { expansion?.isOpen == true && isCut && !voiceOver }

    private func tapped(_ copy: () -> Void) {
        guard let expansion else { return copy() }
        if isOpen {
            expansion.isOpen = false
        } else {
            copy()
            expansion.isOpen = isCut && !voiceOver
        }
    }
}

/// Whether the sheet's location card is open, and where it is, so a tap elsewhere closes it.
@Observable
final class LocationCardExpansion {
    static let space = "locationCardHost"

    var isOpen = false
    /// How far an open card drawn over the rows reaches below its resting place, which the
    /// sheet's scroll range takes in.
    private(set) var overhang: CGFloat = 0
    @ObservationIgnored private(set) var cardFrame: CGRect = .zero

    func cardMoved(to frame: CGRect, overhang: CGFloat) {
        cardFrame = frame
        if self.overhang != overhang { self.overhang = overhang }
    }
}

extension View {
    /// Lets the location card on this sheet open, and closes it on a tap anywhere else.
    func locationCardHost() -> some View { modifier(LocationCardHost()) }
}

private struct LocationCardHost: ViewModifier {
    @State private var expansion = LocationCardExpansion()

    func body(content: Content) -> some View {
        content
            .environment(expansion)
            .coordinateSpace(.named(LocationCardExpansion.space))
            .contentMargins(.bottom, expansion.overhang, for: .scrollContent)
            .simultaneousTapGesture(in: .named(LocationCardExpansion.space)) { location in
                if !expansion.cardFrame.contains(location) { expansion.isOpen = false }
            }
    }
}

/// The copy shows `toast` through the nearest `toastHost()` above it.
struct CopyableValue<Content: View>: View {
    let text: String
    let label: String
    let hint: LocalizedStringResource
    let toast: LocalizedStringResource
    var tap: (_ copy: () -> Void) -> Void = { $0() }
    var holdDelay: Duration? = nil
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        let shown = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if shown.isEmpty {
            content("—")
        } else {
            content(shown).modifier(
                CopyOnTap(text: shown, label: label, hint: hint, toast: toast, tap: tap, holdDelay: holdDelay)
            )
        }
    }
}

private struct CopyOnTap: ViewModifier {
    let text: String
    let label: String
    let hint: LocalizedStringResource
    let toast: LocalizedStringResource
    let tap: (_ copy: () -> Void) -> Void
    let holdDelay: Duration?

    func body(content: Content) -> some View {
        CopyButton(text: text, toast: toast, tap: tap, holdDelay: holdDelay) { content }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(label), \(text)"))
            .accessibilityHint(Text(hint))
    }
}

struct DetailInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textSecondary)
            Spacer()
            Text(value)
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        // Without this the button only reacts on the label and value text,
        // not on the gap between them.
        .contentShape(Rectangle())
    }
}

struct CopyableDetailRow: View {
    let label: String
    let value: String
    let hint: LocalizedStringResource
    let toast: LocalizedStringResource

    var body: some View {
        CopyableValue(text: value, label: label, hint: hint, toast: toast) { DetailInfoRow(label: label, value: $0) }
    }

    static func instructor(_ instructor: String) -> CopyableDetailRow {
        CopyableDetailRow(
            label: String(localized: "course_detail_instructor_label"), value: instructor,
            hint: "course_detail_copy_instructor", toast: "course_detail_instructor_copied"
        )
    }

    static func code(_ courseNo: String) -> CopyableDetailRow {
        CopyableDetailRow(
            label: String(localized: "course_detail_code_label"), value: courseNo,
            hint: "course_detail_copy_code", toast: "course_detail_code_copied"
        )
    }

    static func location(_ classroom: String) -> CopyableDetailRow {
        CopyableDetailRow(
            label: String(localized: "course_detail_location_label"), value: classroom,
            hint: "class_table_copy_location", toast: "class_table_location_copied"
        )
    }
}
