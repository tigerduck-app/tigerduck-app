import Defaults
import SwiftUI

/// Home's greeting: the portal's rule for now, else the built-in one.
struct HomeGreetingText: View {
    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @Default(.appHome) private var home
    @Default(.appLanguage) private var appLanguage

    var body: some View {
        let now = AppClock.now()
        let language = Greeting.language(ofTag: LanguageManager.renderedTag(appLanguage: appLanguage))
        Text(Greeting.text(at: now, home: home, device: app?.backend.identity.uuid ?? "", language: language) ?? now.greetingText())
    }
}
