import Foundation
import Defaults
import os

nonisolated enum NotificationSettingsReconcile {
    typealias LocalPreferences = NotificationSettingsSync.LocalPreferences
    typealias OwnedSection = NotificationSettingsSync.OwnedSection
    typealias DocumentSource = NotificationSettingsSync.DocumentSource
    typealias ReconcileOutcome = NotificationSettingsSync.ReconcileOutcome

    static func documentSource(fromSnapshot json: [String: Any]) -> DocumentSource {
        SettingsDocument.inSnapshot(json, namespace: NotificationSettingsSync.namespace).map(DocumentSource.snapshot) ?? .read
    }

    @MainActor
    static func reconcile(
        store: LiveActivityPreferencesStore,
        client: SettingsDocumentClient,
        cloudSyncEnabled: Bool,
        isPushPending: () -> Bool,
        isCurrent: () -> Bool = { true },
        source: DocumentSource = .read,
        recordSynced: (LocalPreferences) -> Void = { _ in }
    ) async throws -> ReconcileOutcome {
        guard cloudSyncEnabled else { return .skipped }
        guard !isPushPending() else { return .deferredToPendingPush }

        var expected = LocalPreferences(from: store)
        let stored: SettingsDocument
        switch source {
        case .read: stored = try await client.read(namespace: NotificationSettingsSync.namespace)
        case .snapshot(let document): stored = document
        }
        var existing: [String: Any] = [:]
        var mode = SettingsWriteMode.create
        if case .stored(let document, let revision) = stored {
            existing = SettingsDocument.object(from: document)
            mode = .replace(revision: revision)
        }
        var adopted: Set<OwnedSection> = []
        var attempt = 0

        while true {
            guard isCurrent() else { return .abandoned }
            guard !isPushPending(), LocalPreferences(from: store) == expected else {
                return .deferredToPendingPush
            }

            let present = Set(OwnedSection.allCases).filter { existing[$0.rawValue] is [String: Any] }
            if !present.isEmpty {
                apply(Self.document(from: existing, sections: present), to: store)
                adopted.formUnion(present)
                expected = LocalPreferences(from: store)
            }

            let missing = Set(OwnedSection.allCases).subtracting(present)
            guard !missing.isEmpty else {
                recordSynced(expected)
                return .settled(adopted: adopted, seeded: [])
            }
            let updates = try expected.documentUpdates(
                existing: existing,
                includeAssignments: missing.contains(.assignments),
                includeLiveActivity: missing.contains(.liveActivity)
            )
            let body = try JSONSerialization.data(
                withJSONObject: SettingsDocument.merging(updates, into: existing),
                options: [.sortedKeys]
            )
            switch try await client.write(namespace: NotificationSettingsSync.namespace, document: body, mode: mode) {
            case .written:
                if isCurrent() { recordSynced(expected) }
                return .settled(adopted: adopted, seeded: missing)
            case .conflict(let serverDocument, let serverRevision):
                attempt += 1
                guard attempt <= 1 else { throw NotificationSettingsSync.SyncError.conflictNotResolved }
                existing = SettingsDocument.object(from: serverDocument)
                mode = .replace(revision: serverRevision)
            }
        }
    }

    private static func document(
        from object: [String: Any],
        sections: Set<OwnedSection>
    ) -> NotificationSettingsDocument {
        var document = NotificationSettingsDocument()
        if sections.contains(.assignments) {
            document.assignments = decodedSection(object[OwnedSection.assignments.rawValue])
        }
        if sections.contains(.liveActivity) {
            document.liveActivity = decodedSection(object[OwnedSection.liveActivity.rawValue])
        }
        return document
    }

    static func decodedSection<T: Decodable>(_ value: Any?) -> T? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value)
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func resolveOffsets(
        documentMinutes: [Int]?,
        documentHours: [Int]?,
        currentLocal: Set<AssignmentReminderOffset>
    ) -> Set<AssignmentReminderOffset> {
        if let documentMinutes {
            return Set(documentMinutes.compactMap(offset(forMinutes:)))
        }
        guard let documentHours else { return currentLocal }
        let fromDocument = Set(documentHours.compactMap { hours -> AssignmentReminderOffset? in
            let (minutes, overflowed) = hours.multipliedReportingOverflow(by: 60)
            return overflowed ? nil : offset(forMinutes: minutes)
        })
        let localSubHour = currentLocal.filter { $0.timeInterval < 3600 }
        return fromDocument.union(localSubHour)
    }

    static func offset(forMinutes minutes: Int) -> AssignmentReminderOffset? {
        AssignmentReminderOffset.allCases.first { Int($0.timeInterval / 60) == minutes }
    }

    @MainActor
    static func apply(_ document: NotificationSettingsDocument, to store: LiveActivityPreferencesStore) {
        let assignments = document.assignments
        let liveActivity = document.liveActivity
        let classLeadSeconds = liveActivity?.classPreparingLeadSeconds
        let assignmentLeadSeconds = liveActivity?.assignmentLeadSeconds
        store.applyFromNotificationSettingsDocument(
            isAssignmentReminderEnabled: assignments?.enabled ?? store.isAssignmentReminderEnabled,
            assignmentReminderOffsets: resolveOffsets(
                documentMinutes: assignments?.reminderOffsetsMinutes,
                documentHours: assignments?.reminderOffsetsHours,
                currentLocal: store.assignmentReminderOffsets
            ),
            showClassPreparingScenario: liveActivity?.showClassPreparing ?? store.showClassPreparingScenario,
            showInClassScenario: liveActivity?.showInClass ?? store.showInClassScenario,
            showAssignmentScenario: liveActivity?.showAssignment ?? store.showAssignmentScenario,
            classPreparingLeadTime: classLeadSeconds.map { TimeInterval($0) }
                ?? store.classPreparingLeadTime,
            assignmentLiveActivityLeadTime: assignmentLeadSeconds.map { TimeInterval($0) }
                ?? store.assignmentLiveActivityLeadTime
        )
    }
}
