import SwiftUI
import TigerDuckCore

struct NowNextView: View {
    @EnvironmentObject private var store: ScheduleStore

    private var policy: WatchVisualStylePolicy {
        WatchVisualStylePolicy(preset: store.snapshot?.visualPreset ?? .default)
    }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let result = NextClassResolver.resolve(
                courses: store.snapshot?.courses ?? [], now: AppClock.now(), quietDays: store.snapshot?.quietDays ?? []
            )
            ScrollView {
                VStack(spacing: 12) {
                    if let current = result.current {
                        ClassCard(course: current, span: result.currentSpan, caption: nil, policy: policy, language: store.language)
                    }
                    if let next = result.next {
                        ClassCard(
                            course: next, span: nil, caption: result.current == nil ? nil : result.nextTitle(in: store.language),
                            policy: policy, language: store.language
                        )
                    }
                    if result.current == nil && result.next == nil {
                        EmptySchedule(snapshot: store.snapshot, language: store.language)
                    }
                }
                .padding(.horizontal, 8)
            }
            .navigationTitle(result.pageTitle(in: store.language))
        }
    }
}

extension NextClassResolver.Result {
    func nextTitle(in language: AppLanguage) -> String { nextDay.headline(todayKey: "watch_next", in: language) }

    func pageTitle(in language: AppLanguage) -> String {
        if current != nil { return language.string("watch_in_class") }
        return next == nil ? language.string("watch_now_next_title") : nextTitle(in: language)
    }
}

struct EmptySchedule: View {
    let snapshot: WatchSnapshot?
    let language: AppLanguage

    var body: some View {
        let reason = NoClassReason(snapshot)
        ContentUnavailableView(reason.sentence(in: language), systemImage: symbol(reason))
    }

    private func symbol(_ reason: NoClassReason) -> String {
        reason == .notSignedIn ? "person.crop.circle.badge.exclamationmark" : reason.symbol
    }
}

/// A class on now by its name with the time left, one to come by its room.
struct ClassCard: View {
    let course: WatchCourse
    let span: ClosedRange<Date>?
    let caption: String?
    let policy: WatchVisualStylePolicy
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 6) {
            if !policy.usesTintedCardSurface {
                Rectangle()
                    .fill(course.color)
                    .frame(width: 3)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let span {
                    name
                    if !course.classroom.isEmpty {
                        WatchRoom(course: course, font: .title3)
                    }
                    ClassCountdown(span: span, tint: course.color)
                        .padding(.top, 4)
                } else {
                    if let caption {
                        Text(caption)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    WatchRoom(course: course, font: .title)
                    if !course.classroom.isEmpty { name }
                    Text(TimeRange.text(course.startHHmm, course.endHHmm))
                        .accessibilityLabel(TimeRange.spoken(course.startHHmm, course.endHHmm) { language.string($0) })
                        .font(.subheadline)
                        .foregroundStyle(course.timeInk)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(
            policy.cardBackground(for: course.color),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var name: some View {
        Text(course.name)
            .font(.headline)
            .lineLimit(1)
    }
}
