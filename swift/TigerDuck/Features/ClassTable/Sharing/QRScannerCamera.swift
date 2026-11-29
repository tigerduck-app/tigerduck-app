#if os(iOS)
import AVFoundation
import Combine
import SwiftUI
import VisionKit

/// What a scanner page shows of the camera: VisionKit's scanner, AVFoundation's where VisionKit
/// cannot run, or the way to Settings without access. `torch` follows the camera's session.
struct QRScannerCamera: View {
    let onCode: (String) -> Bool
    let torch: ScannerTorch
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera: Camera = .checking

    private enum Camera {
        case checking, dataScanner, captureSession, denied, missing
    }

    var body: some View {
        cameraView
            .task { camera = await Self.cameraState() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, camera == .denied else { return }
                Task { camera = await Self.cameraState() }
            }
            .onReceive(Self.sessionNotes(AVCaptureSession.didStartRunningNotification)) {
                torch.sessionStarted($0.object as? AVCaptureSession)
            }
            .onReceive(Self.sessionNotes(AVCaptureSession.didStopRunningNotification)) { _ in torch.sessionStopped() }
            .onDisappear { torch.sessionStopped() }
    }

    /// A session can post these off the main thread.
    private static func sessionNotes(_ name: Notification.Name) -> some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main)
    }

    @ViewBuilder
    private var cameraView: some View {
        switch camera {
        case .checking, .missing:
            Color.clear
        case .dataScanner:
            QRDataScanner(onCode: onCode).ignoresSafeArea()
        case .captureSession:
            QRCaptureScanner(onCode: onCode).ignoresSafeArea()
        case .denied:
            VStack(spacing: TigerDuckTheme.Spacing.md) {
                Text(String(localized: "class_table_import_camera_denied"))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Button(String(localized: "action_go_to_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .modifier(GlassTextButtonModifier())
            }
            .padding(TigerDuckTheme.Spacing.xl)
        }
    }

    private static func cameraState() async -> Camera {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { return .denied }
        default:
            return .denied
        }
        if DataScannerViewController.isSupported, DataScannerViewController.isAvailable { return .dataScanner }
        return AVCaptureDevice.default(for: .video) == nil ? .missing : .captureSession
    }
}

/// The flashlight's toggle, shown only while the camera has a torch.
struct ScannerTorchToggle: View {
    let torch: ScannerTorch

    var body: some View {
        if let control = torch.control {
            Toggle(isOn: Binding(get: { control.isOn }, set: { torch.turn($0) })) {
                ScannerIconLabel(
                    title: String(localized: "class_table_import_flashlight"),
                    systemImage: control.isOn ? "flashlight.on.fill" : "flashlight.off.fill"
                )
            }
            .toggleStyle(.button)
            .disabled(!control.isEnabled)
        }
    }
}

struct ScannerIconLabel: View {
    let title: String
    let systemImage: String
    /// One frame for every symbol, so narrow and wide ones get the same circle. It lives here to
    /// scale with the row's capped text size.
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = 28

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage).font(.title3).frame(width: side, height: side)
        }
    }
}

struct ScannerGlassIconButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            content.buttonStyle(.bordered).buttonBorderShape(.circle)
        }
    }
}
#endif
