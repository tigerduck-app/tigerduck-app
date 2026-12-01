import Defaults
import SwiftUI

struct HomeGreetingText: View {
    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @Default(.appHome) private var home
    @Default(.appLanguage) private var appLanguage
    @State private var ticker = MinuteTicker(interval: 60)

    var body: some View {
        let _ = ticker.tick
        let _ = AppClockState.shared.version
        let now = AppClock.now()
        let language = Greeting.language(ofTag: LanguageManager.renderedTag(appLanguage: appLanguage))
        Text(Greeting.text(at: now, home: home, device: app?.backend.identity.uuid ?? "", language: language) ?? now.greetingText())
    }
}
