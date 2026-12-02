import SwiftUI

nonisolated enum PageSettings: CaseIterable, Identifiable {
    case home, classTable, mail, library, browser, moodle, accentGradient, aboutOthers

    var id: Self { self }

    var titleKey: LocalizedStringResource {
        switch self {
        case .home: "feature_home"
        case .classTable: "feature_class_table"
        case .mail: "feature_school_mail"
        case .library: "feature_library"
        case .browser: "settings_page_browser"
        case .moodle: "settings_page_moodle"
        case .accentGradient: "settings_accent_gradient_usage"
        case .aboutOthers: "settings_about_others"
        }
    }

    var rows: [SettingsRow] {
        SettingsRow.allCases.filter { $0.place == .page(self) }
    }

    func isShown(in state: SettingsState) -> Bool {
        rows.contains { $0.isShown(in: state) }
    }

    func hasMenu(in state: SettingsState) -> Bool {
        let offersLibrarySignOut = self == .library && state.library.isSignedIn
        return offersLibrarySignOut || rows.contains { $0.isShown(in: state) && $0.closedReason(in: state) == nil }
    }
}
