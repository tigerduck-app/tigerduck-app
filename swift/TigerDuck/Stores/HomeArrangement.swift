import Defaults
import Foundation

/// The signed-in student's home page sections and tab bar tabs: the account's `home_layout`
/// document, which is also what the device shows.
@MainActor
final class HomeArrangement: AccountScoped {
    static let shared = HomeArrangement()

    let box: StampedDocumentBox<HomeLayoutDocument>

    init(now: @escaping () -> Date = { Date() }) {
        box = StampedDocumentBox(saved: .homeLayoutDocument, unsent: .homeLayoutPushPending, now: now)
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.forget()
    }

    func forget() {
        Defaults.reset(.homeLayoutDocument, .homeLayoutPushPending)
        box.reload()
    }

    /// The sections the student arranged, or nil for the ones every account starts with.
    var sections: [HomeSection]? {
        let wire = box.document.readable(.layout).flatMap { try? JSONDecoder().decode([HomeSectionWire].self, from: $0) } ?? []
        return wire.isEmpty ? nil : wire.enumerated().map { $1.section(at: $0) }
    }

    /// `initial` is what the home page shows while nothing is saved; saving it changes nothing.
    func setSections(_ sections: [HomeSection], insteadOf initial: [HomeSection], for signIn: SignIn) {
        let wire = sections.map(HomeSectionWire.init)
        guard wire != (self.sections ?? initial).map(HomeSectionWire.init) else { return }
        box.change(for: signIn) { $0.set(.layout, to: wire, at: $1) }
    }

    var tabs: [AppFeature] {
        AppPreferences.decodeConfiguredTabs(box.document.readable(.tabs)) ?? AppFeature.defaultTabs
    }

    func setTabs(_ tabs: [AppFeature], for signIn: SignIn) {
        guard tabs != self.tabs else { return }
        box.change(for: signIn) { $0.set(.tabs, to: tabs.map(\.rawValue), at: $1) }
    }
}
