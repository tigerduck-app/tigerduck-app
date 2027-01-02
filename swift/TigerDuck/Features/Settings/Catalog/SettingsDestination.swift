import SwiftUI

nonisolated enum SettingsDestination: Hashable, Sendable {
    case page(PageSettings)
    case notificationPermissions, liveActivity, assignmentReminders, mailNotifications
    case tigerSync, syncContent, appIcon, apiEndpoint, storage, tabEditor, courseNameSize
}

nonisolated enum SettingsMark: Hashable, Sendable {
    case row(SettingsRow)
    case item(String, section: String?, on: SettingsDestination?)

    var screen: SettingsDestination? {
        switch self {
        case .row(let row): row.route.last
        case .item(_, _, let screen): screen
        }
    }
}

nonisolated struct SettingsItem: Sendable {
    let title: String
    var section: String?
    var opens: SettingsDestination?
    let localizationKeys: [String]

    init(titleKey: LocalizedStringResource, sectionKey: LocalizedStringResource? = nil,
         opens: SettingsDestination? = nil) {
        title = String(localized: titleKey)
        section = sectionKey.map { String(localized: $0) }
        self.opens = opens
        localizationKeys = [titleKey.key] + (sectionKey.map { [$0.key] } ?? [])
    }

    init(title: String, section: String? = nil) {
        self.title = title
        self.section = section
        localizationKeys = []
    }

    func mark(on destination: SettingsDestination) -> SettingsMark {
        .item(title, section: section, on: destination)
    }
}

nonisolated extension SettingsRow {
    var route: [SettingsDestination] {
        guard case .page(let page) = place else { return [] }
        return [.page(page)]
    }

    var itemsOn: SettingsDestination? {
        switch self {
        case .notificationPermissions: .notificationPermissions
        case .liveActivity: .liveActivity
        case .assignmentReminders: .assignmentReminders
        case .mailNotifications: .mailNotifications
        case .tigerSync: .tigerSync
        case .appIcon: .appIcon
        case .apiEndpoint: .apiEndpoint
        case .storage: .storage
        case .tabBar: .tabEditor
        case .courseNameSize: .courseNameSize
        case .mailStorage: .page(.mail)
        case .websiteData: .page(.browser)
        case .moodleStorage: .page(.moodle)
        // The bulletins' rules and Moodle's preferences are the user's own, loaded from their servers.
        case .schoolAccount, .libraryAccount, .mailAccount, .accentColor, .accentGradientOnWidgets,
             .accentGradientOnWatch, .accentGradientOnLiveActivities, .visualPreset, .colorTheme, .bulletinPush,
             .moodleNotifications, .inboxNotifications, .penPalNotifications, .invertSlider, .showAssignmentScores, .classTableList, .classTableExport,
             .pinTodayCourses, .markNow,
             .showClassroom, .outlineRequiredCourses, .showAllPeriods, .showWithdrawnCourses, .englishCourseNames,
             .englishClassroomNames, .mandarinClassroomNames, .reassignCourseColors, .mailDisplayName, .flipToLibrary,
             .language, .addressBar, .moodleOpenIn, .pinMyself, .guessDepartments, .version, .checkForUpdates, .whatsNew,
             .website, .aboutOthers, .serverStatus, .feedback, .privacyPolicy, .deleteAccount, .licenses, .sourceCode: nil
        }
    }
}

nonisolated struct SettingsSearchResult: Identifiable, Equatable {
    let row: SettingsRow
    let path: [String]
    let route: [SettingsDestination]
    let mark: SettingsMark

    var id: SettingsMark { mark }
    var text: String { path.joined(separator: " › ") }
}
