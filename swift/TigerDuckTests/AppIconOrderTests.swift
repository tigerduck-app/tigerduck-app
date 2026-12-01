#if os(iOS)
import Defaults
import Foundation
import Testing
@testable import TigerDuck

/// The Default icon following the order the portal sets (`icon_order`), in `AppIconTests`'s
/// serialized suite, since `AppIconSwitch` refuses a change while another one waits.
extension AppIconTests {
    private static func withIconDefaults(choice: AppIcon?, _ body: () async throws -> Void) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = (Defaults[.appIcon], Defaults[.defaultAppIcon], Defaults[.appliedIconOrder])
            defer { (Defaults[.appIcon], Defaults[.defaultAppIcon], Defaults[.appliedIconOrder]) = saved }
            Defaults[.appIcon] = choice
            Defaults[.defaultAppIcon] = nil
            Defaults[.appliedIconOrder] = nil
            try await body()
        }
    }

    @Test("Default takes the first icon of the order this build ships, once per order")
    func defaultFollowsTheOrderOnce() async {
        await Self.withIconDefaults(choice: nil) {
            let host = FakeAlternateIconHost()
            let order = ["NotInThisBuild", "TigerDuckChristmas", "TigerDuck"]

            await AppIconSwitch.follow(order: order, host: host, primary: Self.primary)
            await AppIconSwitch.follow(order: order, host: host, primary: Self.primary)

            #expect(host.requests == ["TigerDuckChristmas"])
            #expect(Defaults[.defaultAppIcon] == .tigerDuckChristmas)
            #expect(Defaults[.appIcon] == nil)
        }
    }

    @Test("a return to the app and choosing Default again show the order's icon")
    func defaultKeepsTheOrdersIcon() async {
        await Self.withIconDefaults(choice: nil) {
            Defaults[.defaultAppIcon] = .tigerDuckChristmas
            let host = FakeAlternateIconHost()

            await AppIconSwitch.reconcile(host: host, primary: Self.primary)
            host.alternateIconName = "TigerDuck"
            await AppIconSwitch.choose(nil, host: host, primary: Self.primary)

            #expect(host.requests == ["TigerDuckChristmas", "TigerDuckChristmas"])
            #expect(Defaults[.appIcon] == nil)
        }
    }

    @Test("an icon the student picked is never changed by the order")
    func aPickedIconStays() async {
        await Self.withIconDefaults(choice: .tigerDuck) {
            let host = FakeAlternateIconHost(showing: "TigerDuck")

            await AppIconSwitch.follow(order: ["TigerDuckChristmas"], host: host, primary: Self.primary)

            #expect(host.requests.isEmpty)
            #expect(Defaults[.defaultAppIcon] == .tigerDuckChristmas)
        }
    }

    @Test("an order with no icon this build ships returns Default to the primary icon")
    func anUnknownOrderShowsThePrimary() async {
        await Self.withIconDefaults(choice: nil) {
            Defaults[.defaultAppIcon] = .tigerDuckChristmas
            Defaults[.appliedIconOrder] = ["TigerDuckChristmas"]
            let host = FakeAlternateIconHost(showing: "TigerDuckChristmas")

            await AppIconSwitch.follow(order: ["NotInThisBuild"], host: host, primary: Self.primary)

            #expect(host.requests == [nil])
            #expect(Defaults[.defaultAppIcon] == nil)
        }
    }
}
#endif
