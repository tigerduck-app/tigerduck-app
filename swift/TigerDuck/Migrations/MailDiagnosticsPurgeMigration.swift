import Foundation

enum MailDiagnosticsPurgeMigration {
    static let diagnosticsKey = "school_mail_diagnostics"

    private static let doneKey = "MailDiagnosticsPurgeMigration.v1.done"

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        AppUserDefaults.standard.removeObject(forKey: diagnosticsKey)
        AppUserDefaults.standard.set(true, forKey: doneKey)
    }
}
