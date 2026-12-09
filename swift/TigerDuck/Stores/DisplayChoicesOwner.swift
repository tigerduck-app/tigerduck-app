import CryptoKit
import Foundation

/// Whose display settings and layouts the device holds through a sign-out: they stay for that
/// student's next sign-in and go at anyone else's.
@MainActor
enum DisplayChoicesOwner {
    private static let key = AppConstants.KeychainKeys.displayChoicesOwner

    /// Notes the student signing out, or nobody when the sign-out could not read who it was.
    static func remember(_ studentId: String?) {
        guard let studentId else { return KeychainManager.delete(key: key) }
        KeychainManager.saveString(key: key, value: mark(of: studentId))
    }

    static func forgetChoices(unlessOwnedBy studentId: String) {
        guard KeychainManager.loadString(key: key) != mark(of: studentId) else { return }
        ScheduleDisplay.shared.forget()
        HomeArrangement.shared.forget()
    }

    private static func mark(of studentId: String) -> String {
        Data(SHA256.hash(data: Data(studentId.utf8))).hexEncodedString()
    }
}
