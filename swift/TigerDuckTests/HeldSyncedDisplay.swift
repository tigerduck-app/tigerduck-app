import Defaults
import Foundation
@testable import TigerDuck

@MainActor
struct HeldScheduleDisplay {
    private let saved = (Defaults[.scheduleDisplayDocument], Defaults[.scheduleDisplayPushPending])

    func set(_ flag: ScheduleDisplay.Flag, _ isOn: Bool) {
        ScheduleDisplay.shared.set(flag, isOn, for: testSignIn)
    }

    func restore() {
        Defaults[.scheduleDisplayDocument, for: testSignIn] = saved.0
        Defaults[.scheduleDisplayPushPending, for: testSignIn] = saved.1
        ScheduleDisplay.shared.box.reload()
    }
}

@MainActor
struct HeldHomeArrangement {
    private let saved = (Defaults[.homeLayoutDocument], Defaults[.homeLayoutPushPending])

    func restore() {
        Defaults[.homeLayoutDocument, for: testSignIn] = saved.0
        Defaults[.homeLayoutPushPending, for: testSignIn] = saved.1
        HomeArrangement.shared.box.reload()
    }
}
