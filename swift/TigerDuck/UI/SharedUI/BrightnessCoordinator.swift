#if os(iOS)
import SwiftUI
import UIKit

struct WeakScreen: Equatable {
    weak var screen: UIScreen?

    init(_ screen: UIScreen? = nil) {
        self.screen = screen
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.screen === rhs.screen
    }
}

protocol BrightnessControllable: AnyObject {
    var brightness: CGFloat { get set }
}

extension UIScreen: BrightnessControllable {}

@MainActor
final class BrightnessCoordinator {
    static let shared = BrightnessCoordinator()

    private struct Claim {
        weak var panel: (any BrightnessControllable)?
        let saved: CGFloat
        var holders: Set<UUID>
    }

    private var claims: [Claim] = []

    init() {}

    func boost(_ panel: any BrightnessControllable, token: UUID) {
        dropDeadPanels()
        releaseClaims(of: token, keeping: panel)
        if let index = claims.firstIndex(where: { $0.panel === panel }) {
            claims[index].holders.insert(token)
            return
        }
        claims.append(Claim(panel: panel, saved: panel.brightness, holders: [token]))
        panel.brightness = 1.0
    }

    func release(token: UUID) {
        dropDeadPanels()
        releaseClaims(of: token, keeping: nil)
    }

    private func releaseClaims(of token: UUID, keeping survivor: (any BrightnessControllable)?) {
        for index in claims.indices.reversed() {
            if let survivor, claims[index].panel === survivor { continue }
            claims[index].holders.remove(token)
            guard claims[index].holders.isEmpty else { continue }
            claims[index].panel?.brightness = claims[index].saved
            claims.remove(at: index)
        }
    }

    private func dropDeadPanels() {
        claims.removeAll { $0.panel == nil }
    }
}

extension View {
    /// Raises the screen's brightness while a code is shown on one that `HDRQRCodeImage` cannot
    /// light by itself.
    func brightensScreen(forCode isShown: Bool) -> some View {
        modifier(CodeBrightness(isShown: isShown))
    }
}

private struct CodeBrightness: ViewModifier {
    let isShown: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var hostScreen = WeakScreen()
    @State private var isOnScreen = false
    @State private var token = UUID()

    /// Reads `potentialEDRHeadroom`, which Apple documents as queryable before any EDR content is
    /// shown, and which is `1.0` on SDR panels. `currentEDRHeadroom` reads `1.0` until the Metal
    /// layer draws, so it would boost every device. A thermally throttled EDR panel shows the code
    /// at SDR white, which still scans.
    private func screenToBoost(isOnScreen: Bool) -> WeakScreen {
        guard isShown, isOnScreen, scenePhase == .active, let screen = hostScreen.screen,
              !HDRQRCodeImage.isSupported || screen.potentialEDRHeadroom <= 1.0 else { return WeakScreen() }
        return hostScreen
    }

    func body(content: Content) -> some View {
        content
            .onHostScreenChange { hostScreen = WeakScreen($0) }
            .onAppear {
                isOnScreen = true
                follow(screenToBoost(isOnScreen: true))
            }
            .onDisappear {
                isOnScreen = false
                follow(WeakScreen())
            }
            .onChange(of: screenToBoost(isOnScreen: isOnScreen)) { _, wanted in follow(wanted) }
    }

    private func follow(_ wanted: WeakScreen) {
        if let screen = wanted.screen {
            BrightnessCoordinator.shared.boost(screen, token: token)
        } else {
            BrightnessCoordinator.shared.release(token: token)
        }
    }
}
#endif
