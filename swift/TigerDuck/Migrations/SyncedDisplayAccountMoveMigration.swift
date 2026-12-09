import Defaults
import Foundation

/// The class table's display settings, the home page's layout and the tab bar's tabs were kept
/// for the device; they are now the account's, in its `schedule_display` and `home_layout`
/// documents. What the device holds goes to the student signed in, each value that differs from
/// its default stamped older than any change so that one made since on another device wins, and
/// to nobody when no one is signed in: the next student to sign in must not send it on as theirs.
enum SyncedDisplayAccountMoveMigration {
    private static let doneKey = "SyncedDisplayAccountMoveMigration.v1.done"

    private static let flags: [(ScheduleDisplay.Flag, Defaults.Key<Bool?>)] = [
        (.allPeriods, Defaults.Key("alwaysShowPeriodsABC")), (.room, Defaults.Key("showClassroomInClassTable")),
        (.pinToday, Defaults.Key("pinTodayCoursesOnClassTable")), (.outlineRequired, Defaults.Key("outlineRequiredCourses")),
    ]
    private static let layout = Defaults.Key<Data?>("homeSectionLayout")

    static func runIfNeeded(signedIn: Bool, textScale: CourseCardFontScaleStore = CourseCardFontScaleStore()) {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        let signIn = AccountSession.school.currentSignIn
        if signedIn {
            let (display, home) = held(textScale: textScale.read())
            ScheduleDisplay.shared.box.change(for: signIn) { next, _ in next = .merged(local: display, server: next) }
            HomeArrangement.shared.box.change(for: signIn) { next, _ in next = .merged(local: home, server: next) }
        } else {
            textScale.write(CourseCardFontScale.default)
        }
        for (_, key) in flags { key.reset() }
        Defaults.reset(layout, .configuredTabsData)
    }

    private static func held(textScale: Double) -> (ScheduleDisplayDocument, HomeLayoutDocument) {
        let before = DocumentStamp(Date(timeIntervalSince1970: 0))
        var display = ScheduleDisplayDocument()
        for (flag, key) in flags {
            guard let isOn = Defaults[key], isOn != flag.defaultValue else { continue }
            display.flags[flag] = StampedValue(value: isOn, at: before)
        }
        if textScale != CourseCardFontScale.default { display.cardTextScale = StampedValue(value: textScale, at: before) }
        var home = HomeLayoutDocument()
        // The Mac has no home page and its own tabs; what it holds under these keys is not a choice
        // for the student's phones.
        #if os(iOS)
        let initial = HomeLayout.defaultSections().map(HomeSectionWire.init)
        if let sections = Defaults[layout].flatMap({ try? JSONDecoder().decode([HomeSection].self, from: $0) }),
           !sections.isEmpty, sections.map(HomeSectionWire.init) != initial {
            home.set(.layout, to: sections.map(HomeSectionWire.init), at: before)
        }
        if let tabs = AppPreferences.decodeConfiguredTabs(Defaults[.configuredTabsData]), tabs != AppFeature.defaultTabs {
            home.set(.tabs, to: tabs.map(\.rawValue), at: before)
        }
        #endif
        return (display, home)
    }
}
