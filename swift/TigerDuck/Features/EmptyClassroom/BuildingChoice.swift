import Defaults
import Observation
import SwiftUI

@Observable
@MainActor
final class BuildingChoice {
    private(set) var picked = Defaults[.emptyClassroomBuilding]
    private(set) var order = Defaults[.emptyClassroomBuildingOrder]

    func reload() {
        picked = Defaults[.emptyClassroomBuilding]
    }

    func pick(_ building: String) {
        picked = building
        SchoolAccountKeys.pickEmptyClassroomBuilding(building, for: AccountSession.school.currentSignIn)
    }

    func move(in shown: [String], from offsets: IndexSet, to destination: Int) {
        var moved = shown
        moved.move(fromOffsets: offsets, toOffset: destination)
        var next = moved.makeIterator()
        order = BuildingDirectory.ordered(Set(order + shown + BuildingDirectory.usualOrder), by: order).map { code in
            shown.contains(code) ? next.next() ?? code : code
        }
        Defaults[.emptyClassroomBuildingOrder] = order
    }
}
