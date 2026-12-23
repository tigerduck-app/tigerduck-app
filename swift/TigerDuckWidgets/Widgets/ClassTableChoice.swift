import AppIntents
import WidgetKit

struct ClassTableEntity: AppEntity {
    static let ownID = "own"

    let id: String
    let name: String

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("widget_class_table_choice")
    )
    static let defaultQuery = ClassTableQuery()

    static var own: ClassTableEntity {
        ClassTableEntity(id: ownID, name: String(localized: "widget_class_table_own"))
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ClassTableQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ClassTableEntity] {
        let store = WidgetSnapshotStore()
        return identifiers.compactMap { id in
            id == ClassTableEntity.ownID ? .own : store.readPerson(id).map { ClassTableEntity(id: id, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [ClassTableEntity] {
        [.own] + WidgetSnapshotStore().readPeople().map { ClassTableEntity(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> ClassTableEntity? {
        .own
    }
}

struct ChooseClassTableIntent: WidgetConfigurationIntent {
    static let title = LocalizedStringResource("widget_class_table_choose")

    @Parameter(title: LocalizedStringResource("widget_class_table_choice"))
    var classTable: ClassTableEntity?

    var personID: String? {
        classTable?.id == ClassTableEntity.ownID ? nil : classTable?.id
    }
}
