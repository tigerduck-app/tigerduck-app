import SwiftUI

/// The scanner, dark whatever the app's theme, as the class table import's: the camera, the
/// flashlight and what to scan. A code that is no sign-in's says so over the camera.
struct WebLoginScannerView: View {
    let model: WebLoginModel
    @State private var torch = ScannerTorch()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            QRScannerCamera(onCode: model.scanned, torch: torch)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                Text(String(localized: "web_login_scanner_hint"))
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, TigerDuckTheme.Spacing.xl)
                ScannerTorchToggle(torch: torch)
                    .labelStyle(.iconOnly)
                    .controlSize(.large)
                    .modifier(ScannerGlassIconButtonModifier())
            }
            .padding(.bottom, TigerDuckTheme.Spacing.lg)
        }
        .environment(\.colorScheme, .dark)
        .navigationTitle(String(localized: "web_login_scanner_title"))
        .navigationBarTitleDisplayMode(.inline)
        // The bar takes its dark scheme only over a background it shows.
        .toolbarBackground(.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .alert(
            model.notice.map { String(localized: $0.messageKey) } ?? "",
            isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.dismissNotice() } })
        ) {
            Button(String(localized: "action_ok"), role: .cancel) {}
        }
    }
}
