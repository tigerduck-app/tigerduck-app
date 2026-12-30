import SwiftUI
#if os(iOS)
import PassKit
#endif

struct LibraryPageLifecycle: ViewModifier {
    let viewModel: LibraryViewModel

    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @State private var passSuppressionToken: PKSuppressionRequestToken?
    #endif

    func body(content: Content) -> some View {
        content
            .onAppear {
                viewModel.onLibraryStateChanged = { app.library.noteChange() }
                viewModel.load()
                viewModel.onAppear()
                if viewModel.isLoggedIn {
                    suppressExpressTransit()
                }
            }
            .onDisappear {
                viewModel.onDisappear()
                releaseExpressTransit()
            }
            .brightensScreen(forCode: viewModel.isLoggedIn)
            .onChange(of: viewModel.isLoggedIn) { _, loggedIn in
                if loggedIn {
                    suppressExpressTransit()
                } else {
                    releaseExpressTransit()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    viewModel.onAppear()
                    if viewModel.isLoggedIn {
                        suppressExpressTransit()
                    }
                case .background, .inactive:
                    viewModel.stopTimers()
                    releaseExpressTransit()
                @unknown default:
                    viewModel.stopTimers()
                    releaseExpressTransit()
                }
            }
    }

    #if os(iOS)
    private func suppressExpressTransit() {
        guard passSuppressionToken == nil else { return }
        let token = PKPassLibrary.requestAutomaticPassPresentationSuppression { _ in }
        passSuppressionToken = token
    }

    private func releaseExpressTransit() {
        guard let token = passSuppressionToken else { return }
        PKPassLibrary.endAutomaticPassPresentationSuppression(withRequestToken: token)
        passSuppressionToken = nil
    }
    #else
    private func suppressExpressTransit() {}
    private func releaseExpressTransit() {}
    #endif
}
