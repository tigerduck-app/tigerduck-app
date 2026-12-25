import UIKit

final class TimeSliderHaptics {
    private let generator = UISelectionFeedbackGenerator()
    private var lastMark: Date?

    func prepare() {
        generator.prepare()
    }

    func start(at mark: Date?) {
        generator.prepare()
        lastMark = mark
    }

    func move(to mark: Date?) {
        guard mark != lastMark else { return }
        generator.selectionChanged()
        generator.prepare()
        lastMark = mark
    }
}
