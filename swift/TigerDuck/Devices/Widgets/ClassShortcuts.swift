import AppIntents
import SwiftUI
import TigerDuckCore

struct NextClassIntent: AppIntent {
    static let title: LocalizedStringResource = "widget_next_class"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let answer = try ClassAnswer.current()
        return .result(value: answer.next, dialog: "\(answer.next)", view: ClassAnswerView(answer: answer, content: .next))
    }
}

struct TodayClassesIntent: AppIntent {
    static let title: LocalizedStringResource = "siri_today_classes"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let answer = try ClassAnswer.current()
        let text = answer.classes(on: answer.now)
        return .result(value: text, dialog: "\(text)", view: ClassAnswerView(answer: answer, content: .day(answer.now, title: nil)))
    }
}

struct TomorrowClassesIntent: AppIntent {
    static let title: LocalizedStringResource = "siri_tomorrow_classes"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog & ShowsSnippetView {
        let answer = try ClassAnswer.current()
        let tomorrow = WidgetTimelineDerivation.nextMidnight(after: answer.now)
        let text = answer.classes(on: tomorrow)
        return .result(value: text, dialog: "\(text)", view: ClassAnswerView(
            answer: answer, content: .day(tomorrow, title: answer.language.string("widget_tomorrow"))
        ))
    }
}

/// The phrases are translated in `AppShortcuts.xcstrings`; Siri matches only languages listed there.
struct ClassShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextClassIntent(),
            phrases: ["Next class in \(.applicationName)", "Where's my next class in \(.applicationName)"],
            shortTitle: "widget_next_class", systemImageName: "clock"
        )
        AppShortcut(
            intent: TodayClassesIntent(), phrases: ["Today's classes in \(.applicationName)"],
            shortTitle: "siri_today_classes", systemImageName: "calendar.day.timeline.left"
        )
        AppShortcut(
            intent: TomorrowClassesIntent(), phrases: ["Tomorrow's classes in \(.applicationName)"],
            shortTitle: "siri_tomorrow_classes", systemImageName: "calendar"
        )
        AppShortcut(
            intent: OpenLibraryPassIntent(),
            phrases: ["Virtual pass in \(.applicationName)", "Open my \(.applicationName) virtual pass"],
            shortTitle: "library_virtual_pass_title", systemImageName: "qrcode"
        )
    }
}
