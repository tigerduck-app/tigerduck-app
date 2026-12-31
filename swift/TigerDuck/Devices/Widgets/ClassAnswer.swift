import AppIntents
import SwiftUI
import TigerDuckCore
import WidgetKit

struct ClassAnswer {
    let snapshot: WidgetSnapshot
    let now: Date
    let language: AppLanguage

    enum Failure: Error, Equatable, CustomLocalizedStringResourceConvertible {
        case lockedSinceRestart, noClassTable, notSignedIn

        nonisolated var localizedStringResource: LocalizedStringResource {
            switch self {
            case .lockedSinceRestart: "siri_unlock_first"
            case .noClassTable: "siri_open_app_first"
            case .notSignedIn: "siri_not_signed_in"
            }
        }
    }

    static func current(
        store openStore: () -> WidgetSnapshotStore = { WidgetSnapshotStore() },
        storedDataReadsBack: Bool = FirstUnlock.storedDataReadsBack(),
        now: Date = AppClock.now()
    ) throws(Failure) -> ClassAnswer {
        guard storedDataReadsBack else { throw .lockedSinceRestart }
        let store = openStore()
        guard let snapshot = store.readSnapshot() else { throw .noClassTable }
        guard snapshot.isLoggedIn else { throw .notSignedIn }
        return ClassAnswer(snapshot: snapshot, now: now, language: store.language.read())
    }

    var next: String {
        switch WidgetTimelineDerivation.derive(snapshot: snapshot, at: now) {
        case .ongoing(let classes):
            sentence([
                language.string("siri_in_class"), classes[0].course.displayName, classes[0].classroom,
                language.format("siri_until", classes[0].endTime),
            ])
        case .nextToday(let info), .tomorrowFirst(let info):
            sentence([info.day.inlineCaption(info.startTime, in: language), info.course.displayName, info.classroom])
        case .noMoreClasses, .signInRequired:
            language.string("siri_no_classes")
        }
    }

    func classes(on day: Date) -> String {
        let held = WidgetTimelineDerivation.todayRows(snapshot: snapshot, at: day).filter { !$0.isCancelled }
        guard let first = held.first else { return language.string("siri_no_classes") }
        guard held.count > 1 else { return sentence([first.startTime, first.course.displayName, first.classroom]) }
        return language.format("siri_class_count", held.count, first.startTime)
    }

    private func sentence(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: language.string("siri_answer_separator"))
    }
}

struct ClassAnswerView: View {
    enum Content {
        case next
        case day(Date, title: String?)
    }

    let answer: ClassAnswer
    let content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = WidgetPalette.resolve(snapshot: answer.snapshot, colorScheme: colorScheme)
        Group {
            switch content {
            case .next:
                let derived = WidgetTimelineDerivation.derive(snapshot: answer.snapshot, at: answer.now)
                if derived == .noMoreClasses {
                    noClasses
                } else {
                    NextClassView(
                        derived: derived,
                        upNext: WidgetTimelineDerivation.upNext(snapshot: answer.snapshot, at: answer.now, after: derived),
                        palette: palette, family: .systemMedium, clock: answer.now
                    )
                    .frame(height: 140)
                }
            case .day(let day, let title):
                let rows = WidgetDayLayout.rows(snapshot: answer.snapshot, on: day, now: answer.now)
                if rows.isEmpty {
                    noClasses
                } else {
                    TodayColumn(day: day, title: title, rows: rows, palette: palette, showsAll: true)
                }
            }
        }
        .padding()
        .appLanguage(answer.language)
    }

    private var noClasses: some View {
        Text(answer.language.string("siri_no_classes"))
            .font(.headline)
            .frame(maxWidth: .infinity)
    }
}
