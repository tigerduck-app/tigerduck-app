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
            ExpandableCard.location(
                location, label: String(localized: "course_detail_location_label"),
                isChanged: meeting?.hasChangedRoom == true, policy: policy
            )
            ExpandableCard.time(
                time.text, spoken: time.spoken, label: String(localized: "course_detail_time_label"),
                isChanged: time.isChanged, policy: policy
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
        guard let shown = times ?? weekday.flatMap({ course.times(for: $0) }) else {
            let weekly = weekday == nil ? CourseRoster(course).scheduleCode.orDash : "—"
            return (weekly, weekly, false)
        }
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

/// The info rows with the grade the signed-in student got, which another student's course never shows.
struct CourseDetailInfo: View {
    @Environment(AppEnvironment.self) private var app
    let course: CourseStore.Course
    let isOwn: Bool
    @State private var finalGrade: String?

    var body: some View {
        CourseDetailInfoRows(
            course: course, grade: finalGrade ?? (course.isWithdrawn ? String(localized: "score_grade_withdrew") : nil)
        )
        .task(id: [course.semester, course.courseNo, studentId, "\(ScoreReports.revision)"]) {
            finalGrade = studentId.flatMap {
                ScoreReports().finalGrade(of: course.courseNo, in: course.semester, studentId: $0)
            }
        }
    }

    private var studentId: String? { isOwn ? app.authService.storedStudentId : nil }
}

struct CourseDetailInfoRows: View {
    let course: CourseStore.Course
    var grade: String? = nil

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
            if course.credits > 0 || course.maxCount > 0 {
                DetailInfoRow(
                    label: String(localized: "course_detail_credits_label"),
                    value: course.credits.creditsText
                )
                DetailInfoRow(
                    label: String(localized: "course_detail_enrollment_label"),
                    value: "\(course.enrolledCount) / \(course.maxCount)"
                )
            }
            if let grade {
                DetailInfoRow(label: String(localized: "course_detail_grade_label"), value: grade)
            }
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

    var body: some View {
        let layout = dynamicTypeSize.stacksEmphasisCards
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.md))
            : AnyLayout(HStackLayout(spacing: TigerDuckTheme.Spacing.md))
        layout { content }
            .environment(\.emphasisCardsWidth, width)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .drawnOverFollowingRows()
    }
}

extension EnvironmentValues {
    /// The width the emphasis cards share, which an open card spans.
    @Entry var emphasisCardsWidth: CGFloat? = nil
}

extension DynamicTypeSize {
    var stacksEmphasisCards: Bool { isAccessibilitySize }
}

extension View {
    /// Lets an open card inside cover the views after this one. `zIndex` orders only
    /// siblings, so each stack between the card and those views needs it.
    func drawnOverFollowingRows() -> some View { zIndex(1) }
}

struct EmphasisCard: View {
    let label: String
    let value: String
    var spokenValue: String? = nil
    var isChanged = false
    /// The whole value wrapped at full size, where it otherwise takes one line that shrinks to fit.
    var showsWhole = false
    /// Holds the one-line value this wide at `edge`, so it stays in place while its card grows.
    var lineWidth: CGFloat? = nil
    var edge: HorizontalEdge = .leading
    let policy: VisualStylePolicy

    static let valueFont = Font.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            Text(label)
                .font(TigerDuckTheme.Typography.caption)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack(alignment: edge == .leading ? .leading : .trailing) {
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
                        .frame(maxWidth: .infinity, alignment: edge == .leading ? .leading : .trailing)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .compactCardPadding()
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
