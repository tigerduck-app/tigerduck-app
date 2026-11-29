import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "MailDiagnosticsPurgeMigration.v1.done"

@Suite(.serialized)
struct MailDiagnosticsPurgeMigrationTests {
    @Test func deletesTheStoredCheckLog() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: doneKey)
        defer {
            defaults.removeObject(forKey: MailDiagnosticsPurgeMigration.diagnosticsKey)
            defaults.removeObject(forKey: doneKey)
        }
        let record = #"[{"date":0,"trigger":"foreground","result":"no new mail"}]"#
        defaults.set(Data(record.utf8), forKey: MailDiagnosticsPurgeMigration.diagnosticsKey)

        MailDiagnosticsPurgeMigration.runIfNeeded()

        #expect(defaults.object(forKey: MailDiagnosticsPurgeMigration.diagnosticsKey) == nil)
        #expect(defaults.bool(forKey: doneKey))
    }
}
