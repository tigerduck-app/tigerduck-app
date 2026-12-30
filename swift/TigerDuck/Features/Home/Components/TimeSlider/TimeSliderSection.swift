import SwiftUI
import TigerDuckCore

struct TimeSliderSection: View {
    let courses: [CourseStore.Course]
    var onSelectCourse: ((CourseTimeSlot) -> Void)? = nil
    var onSelectClub: ((ClubOccurrence) -> Void)? = nil
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = TimeSliderViewModel(isQuietDay: { !SchoolCalendar.isClassDay($0) })

    var body: some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            sectionHeader
            contentArea
        }
        .onAppear {
            viewModel.configure(courses: courses)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.tick(AppClock.now()) }
        }
        .onChange(of: courses.map { course in
            "\(course.courseNo)|\(course.scheduleJSON)|\(course.classroomMapJSON)|\(course.displayName)"
        }) {
            viewModel.configure(courses: courses)
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        switch NTUSTProtectedAccessState(signedIn: app.authService.hasStoredCredentials, isEmpty: !viewModel.hasItems) {
        case .loginRequired:
            LoginRequiredView(
                layout: .section,
                title: String(localized: "common_not_signed_in"),
                message: String(localized: "home_time_slider_sign_in_required_message"),
                onPrimary: { app.router.presentNTUSTLogin() }
            )
        case .content:
            sliderContent
                .padding(.horizontal, 16)
        case .empty:
            emptyState
                .padding(.horizontal, 16)
        }
    }

    private var sectionHeader: some View {
        HStack {
            Text(String(localized: "home_time_slider_title"))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
            Spacer()
        }
        .overlay(alignment: .trailing) {
            if viewModel.isUserDragging {
                Button(String(localized: "home_time_slider_now")) {
                    viewModel.returnToNow()
                }
                .font(.caption.weight(.semibold))
                .modifier(GlassTextButtonModifier())
                .transition(.opacity.combined(with: .scale(0.85, anchor: .trailing)))
            }
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.top, TigerDuckTheme.Spacing.md)
        .animation(.easeInOut(duration: 0.2), value: viewModel.isUserDragging)
    }

    private var sliderContent: some View {
        let policy = app.preferences.visualStylePolicy
        return TimelineView(.everyMinute) { context in
            VStack(spacing: 12) {
                CourseTimeCard(
                    state: viewModel.currentState,
                    onSelect: onSelectCourse,
                    onSelectClub: onSelectClub,
                    policy: policy
                )

                VStack(spacing: 6) {
                    timeLabel
                        .accessibilityHidden(true)
                    FluidGlassTrackView(
                        viewModel: viewModel,
                        invertDirection: app.preferences.invertSliderDirection,
                        policy: policy
                    )
                }
            }
            // Tick from `.onChange`, not the body: mutating state during body evaluation
            // trips "Modifying state during view update". Pass `AppClock.now()`, not
            // `context.date`, so the next tick does not undo a debug time override.
            .onChange(of: context.date) { _, _ in
                viewModel.tick(AppClock.now())
            }
        }
    }

    private var timeLabel: some View {
        HStack {
            Text(timeLabel(day: \.dayWeekdayString))
                .accessibilityLabel(timeLabel(day: \.spokenDay))
                .font(.caption.bold())
                .foregroundStyle(Color.textPrimary.opacity(0.9))
                .contentTransition(.numericText())
            Spacer()
        }
    }

    private func timeLabel(day: KeyPath<Date, String>) -> String {
        let time = viewModel.selectedTime
        return time.isToday ? time.timeString : "\(time[keyPath: day]) \(time.timeString)"
    }

    private var emptyState: some View {
        EmptyStateView(icon: "book.closed", title: String(localized: "home_time_slider_no_courses"), isCompact: true)
    }
}
