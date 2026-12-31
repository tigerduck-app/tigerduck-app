import SwiftUI
import TigerDuckCore

private let carouselEdgeInset = TigerDuckTheme.Spacing.lg

private let carouselOngoingPeek: CGFloat = 36

func carouselScrollTarget(isOngoing: [Bool], firstOngoingIndex: Int) -> CGFloat {
    guard firstOngoingIndex > 0 else { return 0 }
    var x: CGFloat = 0
    for index in 0..<firstOngoingIndex {
        x += (isOngoing[safe: index] ?? false)
            ? CurrentClassCard.defaultWidth
            : TodayCourseCard.width
        x += TigerDuckTheme.Spacing.md
    }
    return max(0, carouselEdgeInset + x - carouselOngoingPeek)
}

struct TodayCourseCarousel: View {
    private struct Today: Identifiable {
        let course: CourseStore.Course
        let meetings: [CourseTimeSlot]
        var id: String { course.courseNo }
    }

    let courses: [CourseStore.Course]
    let hasAssignment: (String) -> Bool
    var ongoing: [OngoingCourseInfo] = []
    var changes: SchoolCalendar.Changes = .empty
    var onSelect: ((CourseStore.Course) -> Void)? = nil
    var onSelectOngoing: ((OngoingCourseInfo) -> Void)? = nil

    #if os(iOS)
    @State private var scrollPosition = ScrollPosition()
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let _ = AppClockState.shared.version
        if courses.isEmpty {
            noCourseView
        } else {
            carousel
        }
    }

    private var carousel: some View {
        let today = todayCourses
        let ongoingByCourseNo = ongoingByCourseNo
        let isOngoing = today.map { ongoingByCourseNo[$0.id] != nil }
        let row = ScrollView(.horizontal, showsIndicators: false) {
            EqualHeightHStack(alignment: .top, spacing: TigerDuckTheme.Spacing.md) {
                ForEach(today) { entry in
                    let course = entry.course
                    if let info = ongoingByCourseNo[course.courseNo] {
                        CurrentClassCard(
                            info: info,
                            hasAssignment: hasAssignment(course.courseNo),
                            onTap: {
                                if let onSelectOngoing {
                                    onSelectOngoing(info)
                                } else {
                                    onSelect?(course)
                                }
                            }
                        )
                    } else {
                        Button {
                            onSelect?(course)
                        } label: {
                            TodayCourseCard(course: course, meetings: entry.meetings, showBadge: hasAssignment(course.courseNo))
                        }
                        .buttonStyle(.plain)
                        .opacity(max(entry.meetings.opacity(at: AppClock.now()), contrast == .increased ? 0.8 : 0))
                    }
                }
            }
            .padding(.horizontal, carouselEdgeInset)
        }
        // The cards' shadows fall outside the row.
        .scrollClipDisabled()

        // Only iOS presents this view (the Mac uses MacClassTableView), and
        // ScrollPosition needs macOS 15 against a macOS 14 deployment target, so
        // the self-scroll is compiled for iOS alone instead of gated at runtime.
        #if os(iOS)
        return row
            .scrollPosition($scrollPosition)
            .onChange(of: isOngoing.firstIndex(of: true) ?? -1, initial: true) { _, index in
                guard index > 0 else { return }
                withAnimation(reduceMotion ? nil : .default) {
                    scrollPosition.scrollTo(
                        x: carouselScrollTarget(isOngoing: isOngoing, firstOngoingIndex: index)
                    )
                }
            }
        #else
        return row
        #endif
    }

    private var ongoingByCourseNo: [String: OngoingCourseInfo] {
        Dictionary(ongoing.map { ($0.course.courseNo, $0) }, uniquingKeysWith: { _, last in last })
    }

    private var noCourseView: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.green)
            Text(String(localized: "home_no_courses_today"))
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .cardPadding()
        .presetCard()
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var todayCourses: [Today] {
        let now = AppClock.now()
        return courses
            .map { course in
                let meetings = CourseTimeSlot.buildSlots(from: [course], weekday: now.scheduleWeekday, on: now, changes: changes)
                return Today(course: course, meetings: meetings.heldOrCancelled)
            }
            .sorted { ($0.meetings.first?.start ?? .distantPast) < ($1.meetings.first?.start ?? .distantPast) }
    }
}

extension [CourseTimeSlot] {
    var heldOrCancelled: [CourseTimeSlot] {
        let held = filter { !$0.isCancelled }
        return held.isEmpty ? self : held
    }

    var end: Date? { map(\.end).max() }

    func opacity(at now: Date) -> Double {
        guard let start = first?.start, let end, now > start else { return 1 }
        return now >= end ? 0.35 : 1 - now.timeIntervalSince(start) / end.timeIntervalSince(start) * 0.6
    }
}

struct TodayCourseCard: View {
    static let width: CGFloat = 140

    let course: CourseStore.Course
    /// Today's, as `heldOrCancelled` leaves them.
    let meetings: [CourseTimeSlot]
    var showBadge: Bool = false

    private var isCancelled: Bool { meetings.contains(where: \.isCancelled) }

    private var room: Text {
        if isCancelled { return .cancelledClass.foregroundStyle(Color.textSecondary) }
        guard meetings.contains(where: \.hasChangedRoom) else {
            return Text(course.classroom(for: AppClock.now().scheduleWeekday)).foregroundStyle(Color.textSecondary)
        }
        var seen = Set<String>()
        return .changedRoom(meetings.map(\.room).filter { seen.insert($0).inserted }.joined(separator: ", "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            CourseName(course.displayName, isAssessment: meetings.contains { $0.assessment != nil })
                .strikethrough(isCancelled)
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)

            room
                .font(TigerDuckTheme.Typography.caption)

            Spacer(minLength: 0)

            if let start = meetings.first?.start, let end = meetings.end {
                ClassTime(
                    start: start, end: end, isCancelled: isCancelled,
                    isChanged: meetings.contains(where: \.hasChangedTime), ink: .textSecondary
                )
                .font(TigerDuckTheme.Typography.caption)
            }
        }
        .frame(width: Self.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .cardPadding()
        .background(course.color.opacity(TigerDuckTheme.CourseFill.card), in: RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg))
        .presetCard()
        .assignmentBadge(show: showBadge)
    }
}
