import Defaults
import Foundation

/// The kinds of push a student turns off for one device, which only the backend can hold back.
nonisolated enum DevicePushSwitch: String, Sendable {
    case bulletin, penPal

    var key: Defaults.Key<Bool> {
        switch self {
        case .bulletin: .bulletinPushEnabled
        case .penPal: .penPalPushEnabled
        }
    }

    /// The setting the backend answers with.
    func send(_ enabled: Bool, deviceId: String, through client: PushAPIClient, for signIn: SignIn) async throws -> Bool? {
        switch self {
        case .bulletin:
            try await client.updateDevicePreferences(deviceId: deviceId, bulletinPushEnabled: enabled, for: signIn).bulletinPushEnabled
        case .penPal:
            try await client.updateDevicePreferences(deviceId: deviceId, penPalPushEnabled: enabled, for: signIn).penPalPushEnabled
        }
    }
}
