import SwiftUI
import TigerDuckCore

struct CurrentClassCard: View {
    static let defaultWidth: CGFloat = 200

    let info: OngoingCourseInfo
    var hasAssignment: Bool = false
    var width: CGFloat? = CurrentClassCard.defaultWidth
    var onTap: (() -> Void)? = nil

    var body: some View {
        let _ = AppClockState.shared.version

        let card = VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            CourseName(info.course.displayName, isAssessment: info.slot.assessment != nil)
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(2)

            let classroom = info.classroom
            if !classroom.isEmpty {
                (info.slot.hasChangedRoom ? Text.changedRoom(classroom) : Text(classroom).foregroundStyle(Color.textSecondary))
                    .font(TigerDuckTheme.Typography.caption)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(info.course.color)
                .accessibilityLabel(String(localized: "course_card_current_class"))

            ClassTime(
                start: info.slot.start, end: info.slot.end, isCancelled: false,
                isChanged: info.slot.hasChangedTime, ink: .textSecondary
            )
            .font(TigerDuckTheme.Typography.caption)
        }
        .frame(width: width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .cardPadding()
        .background(info.course.color.opacity(TigerDuckTheme.CourseFill.card), in: RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg))
        .presetCard()
        .assignmentBadge(show: hasAssignment)

        if let onTap {
            Button(action: onTap) { card }
                .buttonStyle(.plain)
        } else {
            card
        }
    }

    private var progress: Double {
        let span = info.endMinute - info.startMinute
        guard span > 0 else { return 0 }
        let now = AppClock.now()
        let minute = TaipeiTime.minuteOfDay(now)
        return min(max(Double(minute - info.startMinute) / Double(span), 0), 1)
    }
}

struct ClassTime: View {
    let start: Date
    let end: Date
    let isCancelled: Bool
    let isChanged: Bool
    let ink: Color

    var body: some View {
        let showsChange = isChanged && !isCancelled
        HStack(spacing: 3) {
            if showsChange {
                Image(systemName: "clock.fill")
                    .font(.caption2)
                    .accessibilityHidden(true)
            }
            Text(TimeRange.text(start.timeString, end.timeString))
                .strikethrough(isCancelled)
                .accessibilityLabel(TimeRange.spoken(start.timeString, end.timeString))
        }
        .foregroundStyle(showsChange ? Color.changeInk : ink)
    }
}
