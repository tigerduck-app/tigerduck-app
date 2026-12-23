import Defaults
import SwiftUI

struct SyncContentSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Default(.syncCourses) private var syncsCourses
    @State private var question = SyncOffQuestion()

    var body: some View {
        let signIn = app.authService.session.currentSignIn
        Form {
            SyncContentToggles(
                question: question, signIn: signIn,
                stopping: { SyncedFeature.stopping(without: $0, of: app.liveActivity.preferences).map(\.name) },
                set: { SyncSwitches(app: app, signIn: signIn).set($0, to: $1) }
            )
        }
        .animation(reduceMotion ? nil : .smoothSpring, value: syncsCourses)
        .navigationTitle(String(localized: "sync_content_nav_label"))
        .reenableConflictAlert()
        .syncOffQuestion(question) {
            question.turnOff($0, send: app.pushSchedule.confirmOff)
        }
    }
}
