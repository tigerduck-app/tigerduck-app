import SwiftUI

/// A screen Settings opens that search reaches: a page's settings, or the screen a row or an item
/// opens.
nonisolated enum SettingsDestination: Hashable, Sendable {
    case page(PageSettings)
    case notificationPermissions, liveActivity, assignmentReminders, classReminders, mailNotifications
    case tigerSync, syncContent, appIcon, apiEndpoint, storage, tabEditor, courseNameSize
}

/// What a search result scrolls to and flashes: a catalog row, or an item named by its title and,
/// where its screen shows that title in two sections, its section.
nonisolated enum SettingsMark: Hashable, Sendable {
    case row(SettingsRow)
    case item(String, section: String?, on: SettingsDestination?)

    /// The screen the mark is on, nil for the Settings root.
    var screen: SettingsDestination? {
        switch self {
        case .row(let row): row.route.last
        case .item(_, _, let screen): screen
        }
    }
}

/// An item on a screen Settings opens, beyond the catalog's rows, which search finds under the row
/// that opens the screen.
nonisolated struct SettingsItem: Sendable {
    let title: String
    var section: String?
    var opens: SettingsDestination?

    init(titleKey: LocalizedStringResource, sectionKey: LocalizedStringResource? = nil,
         opens: SettingsDestination? = nil) {
        title = String(localized: titleKey)
        section = sectionKey.map { String(localized: $0) }
        self.opens = opens
    }

    init(title: String, section: String? = nil) {
        self.title = title
        self.section = section
    }

    func mark(on destination: SettingsDestination) -> SettingsMark {
        .item(title, section: section, on: destination)
    }
}

nonisolated extension SettingsRow {
    /// The screens a tap opens on the way to the row.
    var route: [SettingsDestination] {
        guard case .page(let page) = place else { return [] }
        return [.page(page)]
    }

    /// Where the row's items are: the screen it opens, or its own page for a page's storage, which
    /// lists the stored kinds under the row's header. Nil for a row with no items of its own.
    var itemsOn: SettingsDestination? {
        switch self {
        case .notificationPermissions: .notificationPermissions
        case .liveActivity: .liveActivity
        case .assignmentReminders: .assignmentReminders
        case .classReminders: .classReminders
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
        // Signed in in place, switches, pickers and links out, and pages of their own rows. The
        // bulletins' rules and Moodle's preferences are the user's own, loaded from their servers.
        case .schoolAccount, .libraryAccount, .mailAccount, .accentColor, .accentGradientOnWidgets,
             .accentGradientOnWatch, .accentGradientOnLiveActivities, .visualPreset, .colorTheme, .bulletinPush,
             .moodleNotifications, .showFullDueDate, .invertSlider, .classTableList, .pinTodayCourses,
             .showClassroom, .outlineRequiredCourses, .showAllPeriods, .englishCourseNames, .englishClassroomNames,
             .mandarinClassroomNames, .reassignCourseColors, .mailDisplayName, .flipToLibrary, .language,
             .addressBar, .moodleOpenIn, .pinMyself, .version, .checkForUpdates, .whatsNew, .website,
             .aboutOthers, .serverStatus, .feedback, .privacyPolicy, .deleteAccount, .licenses, .sourceCode: nil
        }
    }
}

nonisolated struct SettingsSearchResult: Identifiable, Equatable {
    let row: SettingsRow
    let path: [String]
    /// The screens a tap opens, in order; empty for a row on the Settings root.
    let route: [SettingsDestination]
    let mark: SettingsMark

    var id: SettingsMark { mark }
    var text: String { path.joined(separator: " › ") }
}
