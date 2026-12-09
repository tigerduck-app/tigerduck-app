import Defaults
import Foundation

/// Moves the device-wide display settings, home page layout and tabs of an earlier build into the
/// signed-in student's `schedule_display` and `home_layout` documents. Each value that differs
/// from its default is stamped older than any change, so that one made on another device wins.
/// With no one signed in they go to nobody: the next student to sign in must not send them on as
/// theirs.
enum SyncedDisplayAccountMoveMigration {
    private static let doneKey = "SyncedDisplayAccountMoveMigration.v1.done"
    /// What an earlier build multiplied a text scale by, where this one multiplies by
    /// `CourseCardFontScale.baselineMultiplier`.
    private static let earlierTextMultiplier = 1.4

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
            let (display, home) = held(textScale: textScale.chosen())
            ScheduleDisplay.shared.box.change(for: signIn) { next, _ in next = .merged(local: display, server: next) }
            HomeArrangement.shared.box.change(for: signIn) { next, _ in next = .merged(local: home, server: next) }
        } else {
            textScale.write(CourseCardFontScale.default)
        }
        for (_, key) in flags { key.reset() }
        Defaults.reset(layout, .configuredTabsData)
    }

    private static func held(textScale: Double?) -> (ScheduleDisplayDocument, HomeLayoutDocument) {
        let before = DocumentStamp(Date(timeIntervalSince1970: 0))
        var display = ScheduleDisplayDocument()
        for (flag, key) in flags {
            guard let isOn = Defaults[key], isOn != flag.defaultValue else { continue }
            display.flags[flag] = StampedValue(value: isOn, at: before)
        }
        // A size the student chose stays as large on screen: the nearest step to what it drew.
        let scale = textScale.map { CourseCardFontScale.normalize($0 * earlierTextMultiplier / CourseCardFontScale.baselineMultiplier) }
        if let scale, scale != CourseCardFontScale.default { display.cardTextScale = StampedValue(value: scale, at: before) }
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
