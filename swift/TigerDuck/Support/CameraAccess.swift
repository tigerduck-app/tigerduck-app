#if os(iOS)
import AVFoundation

enum CameraAccess {
    /// Asks once; a person who said no changes it in Settings.
    static func request() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }
}
#endif
