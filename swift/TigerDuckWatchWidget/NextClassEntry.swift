import WidgetKit
import Foundation
import TigerDuckCore

nonisolated struct NextClassEntry: TimelineEntry {
    let date: Date
    let current: WatchCourse?
    let next: WatchCourse?
    let nextDay: NextClassResolver.Day
    let currentSpan: ClosedRange<Date>?
    let accentHex: String
    let languageTag: String?
    let relevance: TimelineEntryRelevance?
    var noClassReason: NoClassReason = .noClasses

    var language: AppLanguage { AppLanguage(tag: languageTag) }

    func captioned(_ time: String) -> String {
        current == nil ? nextDay.inlineCaption(time, in: language) : time
    }

    var spokenSummary: String {
        guard let course = current ?? next else { return noClassReason.sentence(in: language) }
        return "\(course.roomOrName), \(captioned(TimeRange.spoken(course.startHHmm, course.endHHmm) { language.string($0) }))"
    }
}

nonisolated enum NoClassReason {
    case noClasses, notSynced, notSignedIn

    init(_ snapshot: WatchSnapshot?) {
        guard let snapshot else { self = .notSynced; return }
        self = snapshot.loggedIn ? .noClasses : .notSignedIn
    }

    var symbol: String { self == .noClasses ? "calendar" : "iphone.gen3" }

    func label(in language: AppLanguage) -> String {
        switch self {
        case .noClasses: language.string("watch_no_classes")
        case .notSynced: language.string("watch_not_synced")
        case .notSignedIn: language.string("watch_not_signed_in")
        }
    }

    func sentence(in language: AppLanguage) -> String {
        switch self {
        case .noClasses: language.string("watch_no_upcoming_classes")
        case .notSynced: language.string("watch_open_phone_to_sync")
        case .notSignedIn: language.string("watch_empty_not_signed_in")
        }
    }
}
