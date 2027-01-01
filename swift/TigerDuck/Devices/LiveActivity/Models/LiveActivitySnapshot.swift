import Foundation
import TigerDuckCore

nonisolated struct LiveActivitySnapshot: Codable, Equatable, Hashable, Sendable {
    let scenario: LiveActivityScenarioKind
    let title: String
    let subtitle: String
    let locationText: String?
    let instructor: String?
    let countdownTarget: Date?
    /// With `countdownTarget` the widget renders `ProgressView(timerInterval:)`, which the system animates on
    /// the device.
    let progressStart: Date?
    let accentHex: Int
    let deepLink: URL?
    let sourceId: String
    /// True when the school changed the room or the time that day, or when the class is an assessment.
    /// Nil is left out of the JSON, so an unchanged class encodes as before and the server passes the
    /// keys on untouched.
    var roomChanged: Bool? = nil
    var timeChanged: Bool? = nil
    var assessment: Bool? = nil
    var accentGradient: AccentGradient? = nil

    /// A push to start cannot update a running activity, so each scenario has an id of its own. The server
    /// builds the same `{scenario}::{source_id}`.
    var composedActivityId: String {
        "\(scenario.rawValue)::\(sourceId)"
    }
}
