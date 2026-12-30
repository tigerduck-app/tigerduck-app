import SwiftUI
import TigerDuckCore

struct TodayView: View {
    @EnvironmentObject private var store: ScheduleStore

    private var todaysCourses: [WatchCourse] {
        guard let snapshot = store.snapshot else { return [] }
        return NextClassResolver.todaysClasses(
            courses: snapshot.courses, now: AppClock.now(), quietDays: snapshot.quietDays
        )
    }

    private var policy: WatchVisualStylePolicy {
        WatchVisualStylePolicy(preset: store.snapshot?.visualPreset ?? .default)
    }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            Group {
                if todaysCourses.isEmpty {
                    EmptySchedule(snapshot: store.snapshot, language: store.language)
                } else {
                    List(todaysCourses) { course in
                        NavigationLink {
                            CourseDetailView(course: course, language: store.language)
                        } label: {
                            TodayRow(course: course, policy: policy, language: store.language)
                        }
                    }
                }
            }
            .navigationTitle(store.language.string("watch_today"))
        }
    }
}

struct TodayRow: View {
    let course: WatchCourse
    let policy: WatchVisualStylePolicy
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 8) {
            if !policy.usesTintedCardSurface {
                Rectangle()
                    .fill(course.color)
                    .frame(width: 3)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    WatchRoom(course: course, font: .title3)
                    Spacer(minLength: 0)
                    Text(course.startHHmm)
                        .accessibilityLabel(TimeRange.spoken(course.startHHmm, course.endHHmm) { language.string($0) })
                        .font(.subheadline)
                        .foregroundStyle(course.startInk)
                        .fixedSize()
                }
                if !course.classroom.isEmpty {
                    Text(course.name)
                        .font(.subheadline)
                        .lineLimit(1)
                }
            }
        }
        .listRowBackground(
            policy.cardBackground(for: course.color)
        )
    }
}
