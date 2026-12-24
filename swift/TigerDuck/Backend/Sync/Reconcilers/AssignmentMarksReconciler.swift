import Foundation
import os

@MainActor
struct AssignmentMarksReconciler: CategoryReconciler {
    var assignments: AssignmentStore = .shared

    init(app: AppEnvironment) {}

    func reconcile(_ pass: FullSyncPass) -> Bool {
        if let reason = pass.marksLeftFor {
            AppLogger.sync.info("[syncOverrides] skipping assignment overrides — \(reason.rawValue, privacy: .public)")
            return false
        }
        let current = assignments.loadArchivedAssignmentIds()
        let merged = Self.mergedMarks(server: pass.serverIgnoredAssignments, local: current, protected: pass.queuedMarkAndIgnoreKeys)
        AppLogger.sync.info("applied: \(merged.count, privacy: .public) archived")
        guard merged != current else { return false }
        assignments.replaceArchivedAssignmentIds(merged, for: pass.signIn)
        return true
    }

    /// App versions up to 4.2.11 also send `locally_completed`, which this one shows as ignored.
    nonisolated static func isIgnored(_ status: String) -> Bool {
        ["archived", "ignored", "locally_completed"].contains(status)
    }

    nonisolated static func ignoredIds(in json: [String: Any]) -> Set<String> {
        let assignments = json["assignments"] as? [[String: Any]] ?? []
        return Set((json["assignment_overrides"] as? [[String: Any]] ?? []).compactMap { row in
            guard let status = row["local_status"] as? String, isIgnored(status) else { return nil }
            if let id = row["moodle_assignment_id"] as? Int { return String(id) }
            guard let assignPk = row["user_assignment_id"] as? Int else { return nil }
            return assignments.first { ($0["id"] as? Int) == assignPk }
                .flatMap { $0["moodle_assignment_id"] as? Int }.map(String.init)
        })
    }

    nonisolated static func mergedMarks(
        server: Set<String>,
        local: Set<String>,
        protected: Set<String>
    ) -> Set<String> {
        server.subtracting(protected).union(local.intersection(protected))
    }

    nonisolated static func assignmentMarksToClear(server: Set<String>, local: Set<String>) -> Set<String> {
        server.subtracting(local)
    }
}
