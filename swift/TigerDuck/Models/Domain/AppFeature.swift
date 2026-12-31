import SwiftUI

nonisolated enum AppFeature: String, CaseIterable, Identifiable, Codable {
    case home
    case classTable
    case calendar
    case announcements

    case gpa
    case courseEvaluation
    case informationSystem
    case courseSelection
    case graduationRequirements
    case schoolMail

    case library
    case discussionRoom
    case libraryLecture

    case freeLunch
    case clubs
    case emptyClassroom
    case penPals
    case scholarship

    case englishVocab

    case more
    case settings

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .home: String(localized: "feature_home")
        case .classTable: String(localized: "feature_class_table")
        case .calendar: String(localized: "feature_calendar")
        case .announcements: String(localized: "feature_announcements")
        case .library: String(localized: "feature_library")
        case .gpa: String(localized: "feature_score")
        case .courseEvaluation: String(localized: "feature_course_evaluation")
        case .informationSystem: String(localized: "feature_information_system")
        case .courseSelection: String(localized: "feature_course_selection")
        case .graduationRequirements: String(localized: "feature_graduation_requirements")
        case .schoolMail: String(localized: "feature_school_mail")
        case .discussionRoom: String(localized: "feature_discussion_room")
        case .libraryLecture: String(localized: "feature_library_lecture")
        case .freeLunch: String(localized: "feature_free_lunch")
        case .clubs: String(localized: "feature_clubs")
        case .emptyClassroom: String(localized: "feature_empty_classroom")
        case .penPals: String(localized: "feature_pen_pals")
        case .scholarship: String(localized: "feature_scholarship")
        case .englishVocab: String(localized: "feature_english_vocab")
        case .more: String(localized: "feature_more")
        case .settings: String(localized: "feature_settings")
        }
    }

    var tabBarDisplayName: String {
        switch self {
        case .home: String(localized: "feature_home_short")
        case .classTable: String(localized: "feature_class_table_short")
        case .calendar: String(localized: "feature_calendar_short")
        case .announcements: String(localized: "feature_announcements_short")
        case .library: String(localized: "feature_library_short")
        case .gpa: String(localized: "feature_score_short")
        case .courseEvaluation: String(localized: "feature_course_evaluation_short")
        case .informationSystem: String(localized: "feature_information_system_short")
        case .courseSelection: String(localized: "feature_course_selection_short")
        case .graduationRequirements: String(localized: "feature_graduation_requirements_short")
        case .schoolMail: String(localized: "feature_school_mail_short")
        case .discussionRoom: String(localized: "feature_discussion_room_short")
        case .libraryLecture: String(localized: "feature_library_lecture_short")
        case .freeLunch: String(localized: "feature_free_lunch_short")
        case .clubs: String(localized: "feature_clubs_short")
        case .emptyClassroom: String(localized: "feature_empty_classroom_short")
        case .scholarship: String(localized: "feature_scholarship_short")
        case .englishVocab: String(localized: "feature_english_vocab_short")
        case .more: String(localized: "feature_more_short")
        case .penPals, .settings: displayName
        }
    }

    var iconName: String {
        switch self {
        case .home: "house.fill"
        case .classTable: "calendar.day.timeline.left"
        case .calendar: "calendar"
        case .announcements: "megaphone.fill"
        case .library: "books.vertical.fill"
        case .gpa: "chart.bar.fill"
        case .courseEvaluation: "checklist"
        case .informationSystem: "building.columns.fill"
        case .courseSelection: "pencil.and.list.clipboard"
        case .graduationRequirements: "graduationcap.fill"
        case .schoolMail: "envelope.fill"
        case .discussionRoom: "door.left.hand.open"
        case .libraryLecture: "mic.fill"
        case .freeLunch: "takeoutbag.and.cup.and.straw.fill"
        case .clubs: "person.3.fill"
        case .emptyClassroom: "building.2.fill"
        case .penPals: "person.2.fill"
        case .scholarship: "banknote.fill"
        case .englishVocab: "textformat.abc"
        case .more: "ellipsis.circle.fill"
        case .settings: "gearshape.fill"
        }
    }

    var isImplemented: Bool {
        switch self {
        case .home, .classTable, .calendar, .library, .announcements, .gpa, .courseEvaluation, .informationSystem,
             .emptyClassroom, .penPals:
            return true
        case .schoolMail:
            return SchoolMailAvailability.isEnabled
        default:
            return false
        }
    }

    var category: FeatureCategory? {
        switch self {
        case .home, .classTable, .calendar, .schoolMail: .page
        case .gpa, .courseEvaluation, .informationSystem, .courseSelection, .graduationRequirements: .academic
        case .library, .discussionRoom, .libraryLecture: .library
        case .announcements, .freeLunch, .clubs, .emptyClassroom, .penPals, .scholarship: .life
        case .englishVocab: .language
        case .settings: .system
        default: nil
        }
    }

    static let pinnableFeatures: [AppFeature] = [
        .home,
        .classTable,
        .calendar,
        .announcements,
        .library,
        .gpa,
        .courseEvaluation,
        .informationSystem,
        .courseSelection,
        .graduationRequirements,
        .schoolMail,
        .discussionRoom,
        .libraryLecture,
        .freeLunch,
        .clubs,
        .emptyClassroom,
        .penPals,
        .scholarship,
        .englishVocab,
    ].filter(\.isImplemented)

    static let libraryRelatedFeatures: Set<AppFeature> = [.library, .discussionRoom, .libraryLecture]

    /// pushes `moreDeepLink`. A selection no `Tab` matches breaks the `TabView`.
    static func tabRoute(
        to feature: AppFeature,
        visibleTabs: [AppFeature]
    ) -> (tab: AppFeature, moreDeepLink: AppFeature?) {
        visibleTabs.contains(feature) ? (feature, nil) : (.more, feature)
    }

    static func selection(_ selected: AppFeature, keptOn visibleTabs: [AppFeature]) -> AppFeature {
        if selected == .more || visibleTabs.contains(selected) { return selected }
        return visibleTabs.first ?? .more
    }

    static let defaultTabs: [AppFeature] = [
        .home, .classTable, .schoolMail, .library,
    ].filter(\.isImplemented)

    static let maxTabs = 4

    static let moreFeatures: [AppFeature] = [
        .home,
        .classTable,
        .calendar,
        .announcements,
        .gpa,
        .courseEvaluation,
        .informationSystem,
        .courseSelection,
        .graduationRequirements,
        .schoolMail,
        .library,
        .discussionRoom,
        .libraryLecture,
        .freeLunch,
        .clubs,
        .emptyClassroom,
        .penPals,
        .scholarship,
        .englishVocab,
    ].filter(\.isImplemented)

    static let widgetFeatures: [AppFeature] = [
        .announcements,
        .freeLunch,
        .clubs,
        .emptyClassroom,
        .gpa,
        .scholarship,
        .englishVocab,
    ].filter(\.isImplemented)
}

enum FeatureCategory: String, CaseIterable, Identifiable {
    case page
    case academic
    case library
    case life
    case language
    case system

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .page: String(localized: "more_section_pages")
        case .academic: String(localized: "feature_category_academic")
        case .library: String(localized: "feature_category_library")
        case .life: String(localized: "feature_category_life")
        case .language: String(localized: "feature_category_language")
        case .system: String(localized: "feature_category_system")
        }
    }
}
