import Defaults
import Foundation

/// How the signed-in student has the class table drawn: the account's `schedule_display`
/// document, which is also what the device shows.
@MainActor
final class ScheduleDisplay: AccountScoped {
    typealias Flag = ScheduleDisplayDocument.Flag

    static let shared = ScheduleDisplay()

    let box: StampedDocumentBox<ScheduleDisplayDocument>
    private let widgets: WidgetReloadCoordinator
    private let widgetTextScale: CourseCardFontScaleStore

    init(
        now: @escaping () -> Date = { Date() }, widgets: WidgetReloadCoordinator = WidgetReloadCoordinator(),
        widgetTextScale: CourseCardFontScaleStore = CourseCardFontScaleStore()
    ) {
        box = StampedDocumentBox(saved: .scheduleDisplayDocument, unsent: .scheduleDisplayPushPending, now: now)
        self.widgets = widgets
        self.widgetTextScale = widgetTextScale
        box.onSave = { [weak self] in self?.showCardTextScaleOnWidgets() }
        showCardTextScaleOnWidgets()
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.forget()
    }

    func forget() {
        Defaults.reset(.scheduleDisplayDocument, .scheduleDisplayPushPending)
        box.reload()
    }

    func isOn(_ flag: Flag) -> Bool {
        box.document.flags[flag]?.value ?? flag.defaultValue
    }

    func set(_ flag: Flag, _ isOn: Bool, for signIn: SignIn) {
        guard isOn != self.isOn(flag) else { return }
        box.change(for: signIn) { $0.flags[flag] = StampedValue(value: isOn, at: $1) }
    }

    var cardTextScale: Double {
        CourseCardFontScale.normalize(box.document.cardTextScale?.value ?? CourseCardFontScale.default)
    }

    func setCardTextScale(_ scale: Double, for signIn: SignIn) {
        let scale = CourseCardFontScale.normalize(scale)
        guard scale != cardTextScale else { return }
        box.change(for: signIn) { $0.cardTextScale = StampedValue(value: scale, at: $1) }
    }

    /// The widgets draw course names from the App Group's copy of the scale. The Mac's stay at the
    /// default (docs/decisions/0004-course-font-scale-ios-only.md).
    private func showCardTextScaleOnWidgets() {
        #if os(iOS)
        guard widgetTextScale.read() != cardTextScale else { return }
        widgetTextScale.write(cardTextScale)
        widgets.requestReload()
        #endif
    }
}
