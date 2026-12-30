#if os(macOS)
import SwiftUI
import TigerDuckCore

/// macOS desktop widgets would need pbxproj changes to `TigerDuckWidgetsExtension`, whose
/// `SUPPORTED_PLATFORMS` is `"iphoneos iphonesimulator"`. Until that target supports Mac,
/// two of its widgets, today's schedule and the next class, render here as cards. They
struct MacHomeWidgetsRow: View {
    let courses: [SDCourse]

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: AppClock.now())
        }
    }

    private func content(now: Date) -> some View {
        let todaySlots = todaySlots(for: now)
        let upcomingSlots = upcomingSlots(for: now)
        return HStack(alignment: .top, spacing: 14) {
            TodayScheduleWidgetCard(slots: todaySlots, now: now)
                .frame(maxWidth: .infinity)
            NextClassWidgetCard(slots: upcomingSlots, now: now)
                .frame(maxWidth: .infinity)
        }
    }

    private func todaySlots(for now: Date) -> [CourseTimeSlot] {
        CourseTimeSlot.meetingSlots(from: courses, on: now, isClassDay: isClassDay)
    }

    private func isClassDay(_ day: Date) -> Bool {
        let store = AcademicCalendarStore.shared
        return store.calendar.quietDays(
            optedIn: store.optedInHolidayIDs, semester: CourseSelectionService.currentSemesterCode()
        ).isClassDay(day)
    }

    private func upcomingSlots(for now: Date) -> [CourseTimeSlot] {
        let calendar = TaipeiTime.calendar
        let start = calendar.startOfDay(for: now)
        let changes = CourseChanges.cached
        var slots: [CourseTimeSlot] = []
        for offset in 0...7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            slots.append(contentsOf: CourseTimeSlot.meetingSlots(
                from: courses, on: date, isClassDay: isClassDay, changes: changes
            ))
        }
        return slots.sorted { $0.start < $1.start }
    }
}

private struct TodayScheduleWidgetCard: View {
    let slots: [CourseTimeSlot]
    let now: Date

    var body: some View {
        widgetCard(title: String(localized: "calendar_today"), systemImage: "calendar.day.timeline.left") {
            if slots.isEmpty {
                empty(label: String(localized: "widget_no_classes_today"))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(slots.prefix(6)) { slot in
                        scheduleRow(slot)
                    }
                    if slots.count > 6 {
                        Text(String(format: String(localized: "desktop_widget_more_count"), slots.count - 6))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func scheduleRow(_ slot: CourseTimeSlot) -> some View {
        let color = TigerDuckTheme.courseColor(for: slot.courseKey)
        let isPast = slot.end <= now
        let isLive = slot.isOn(at: now)
        let primary: Color = isLive ? .white : .primary
        let secondary: Color = isLive ? Color.white.opacity(0.85) : .secondary
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(isLive ? Color.white.opacity(0.9) : color)
                .frame(width: 3, height: 22)
            Text(slot.start.timeString)
                .font(.caption.monospacedDigit())
                .foregroundStyle(secondary)
                .frame(width: 48, alignment: .leading)
            CourseName(slot.title, isAssessment: slot.assessment != nil)
                .font(.callout)
                .foregroundStyle(primary)
                .lineLimit(1)
            Spacer()
            if isLive {
                Text(String(localized: "desktop_widget_now"))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.95)))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isLive ? color : color.opacity(0.10))
        )
        .opacity(isPast && !isLive ? 0.45 : 1)
    }
}

private struct NextClassWidgetCard: View {
    let slots: [CourseTimeSlot]
    let now: Date

    var body: some View {
        widgetCard(title: String(localized: "widget_next_class"), systemImage: "arrow.right.circle") {
            if let target = nextOrCurrent {
                let primary = target.slots[0]
                let color = TigerDuckTheme.courseColor(for: primary.courseKey)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(TimeRange.text(primary.start.timeString, primary.end.timeString))
                            .accessibilityLabel(TimeRange.spoken(primary.start.timeString, primary.end.timeString))
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        if case .live = target.kind {
                            Text(String(localized: "live_activity_status_in_class").uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(color))
                        }
                    }
                    if target.slots.count >= 2 {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(target.slots, id: \.courseKey) { slot in
                                CourseName(slot.title, isAssessment: slot.assessment != nil)
                                    .font(.title3.bold())
                                    .lineLimit(1)
                            }
                        }
                    } else {
                        CourseName(primary.title, isAssessment: primary.assessment != nil)
                            .font(.title3.bold())
                            .lineLimit(2)
                        let classroom = primary.room
                        if primary.hasChangedRoom, !classroom.isEmpty {
                            Text.changedRoom(classroom)
                                .font(.callout)
                                .lineLimit(1)
                        } else if !classroom.isEmpty {
                            Label(classroom, systemImage: "mappin.and.ellipse")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(target.countdownLabel(from: now))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.primary)
                        .padding(.top, 2)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                empty(label: String(localized: "widget_no_more_classes"))
            }
        }
    }

    private var nextOrCurrent: NextClassTarget? {
        let liveSlots = ClassTimeline.running(at: now, in: slots)
        if let targetStart = liveSlots.map(\.start).max() {
            let tiedLive = liveSlots.filter { $0.start == targetStart }
            return NextClassTarget(slots: tiedLive, kind: .live)
        }
        guard let earliestNext = ClassTimeline.next(after: now, in: slots) else { return nil }
        let tied = slots.filter { $0.start == earliestNext.start }
        return NextClassTarget(slots: tied, kind: .upcoming)
    }
}

private struct NextClassTarget {
    enum Kind {
        case live
        case upcoming
    }

    let slots: [CourseTimeSlot]
    let kind: Kind

    func countdownLabel(from now: Date) -> String {
        let start = slots[0].start
        let end = slots.map(\.end).max() ?? slots[0].end
        if start <= now && now < end {
            let remaining = max(0, Int(end.timeIntervalSince(now)))
            return String(format: String(localized: "desktop_widget_ends_in"), format(remaining))
        }
        let until = max(0, Int(start.timeIntervalSince(now)))
        return String(format: String(localized: "desktop_widget_starts_in"), format(until))
    }

    private func format(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }
}

@ViewBuilder
private func widgetCard<Content: View>(
    title: String,
    systemImage: String,
    @ViewBuilder content: () -> Content
) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(16)
    .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
    .background(
        RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg, style: .continuous)
            .fill(.ultraThinMaterial)
    )
    .overlay(
        RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg, style: .continuous)
            .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
    )
}

private func empty(label: String) -> some View {
    HStack {
        Image(systemName: "checkmark.circle")
            .foregroundStyle(.secondary)
        Text(label)
            .font(.callout)
            .foregroundStyle(.secondary)
        Spacer()
    }
    .frame(maxWidth: .infinity, minHeight: 80)
}
#endif
