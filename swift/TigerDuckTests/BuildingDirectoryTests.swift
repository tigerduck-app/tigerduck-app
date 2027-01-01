import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

struct BuildingDirectoryTests {
    private static let rooms = RoomSuggestionTests.rooms

    @Test("every building with rooms that day, with how many are free at the period")
    func buildings() {
        let directory = BuildingDirectory(rooms: Self.rooms, period: 2)
        #expect(directory.buildings.map(\.code) == ["TR", "IB", "T4", "T3", "EE", "E1", "E2"])
        let free = Dictionary(uniqueKeysWithValues: directory.buildings.map { ($0.code, $0.free?.count) })
        #expect(free == ["E1": 0, "E2": 1, "EE": 1, "IB": 4, "T3": 0, "T4": 3, "TR": 7])
    }

    @Test("a building's free rooms by floor, lowest first, in room order")
    func floors() {
        let floors = BuildingDirectory(rooms: Self.rooms, period: 2).floors(of: "TR")
        #expect(floors.map(\.label) == ["2F", "3F", "4F", "6F"])
        #expect(floors.map { $0.rooms.map(\.room) } == [
            ["TR-210", "TR-212"],
            ["TR-309", "TR-310-1", "TR-311"],
            ["TR-412-1"],
            ["TR-611"],
        ])
        #expect(BuildingDirectory(rooms: Self.rooms, period: 2).floors(of: "T3").isEmpty)
    }

    @Test("the nearest two other buildings with a free room")
    func nearby() {
        let directory = BuildingDirectory(rooms: Self.rooms, period: 2)
        #expect(directory.nearby("T3").map(\.code) == ["T4", "TR"])
        #expect(directory.nearby("E1").map(\.code) == ["T4", "E2"])
    }

    @Test("the last pick while it has rooms that day, else the one nearest the class with a free room, else the first")
    func defaultBuilding() {
        let directory = BuildingDirectory(rooms: Self.rooms, period: 2)
        #expect(directory.defaultBuilding(picked: "T3", near: "IB") == "T3")
        #expect(directory.defaultBuilding(picked: "MA", near: "IB") == "IB")
        #expect(directory.defaultBuilding(picked: nil, near: "MA") == "E2")
        #expect(directory.defaultBuilding(picked: nil, near: "E1") == "T4")
        #expect(directory.defaultBuilding(picked: nil, near: nil) == "TR")
        #expect(directory.defaultBuilding(picked: nil, near: "HHC-A") == "TR")
        #expect(BuildingDirectory(rooms: [], period: 2).defaultBuilding(picked: "TR", near: nil) == nil)
    }

    @Test("the buildings the user moved come in their order, the others in the usual one, then by code")
    func order() {
        #expect(BuildingDirectory.ordered(["RB", "E1", "MA", "IB", "TR"], by: ["E1", "MA"]) == ["E1", "MA", "TR", "IB", "RB"])
    }

    @Test("a building whose rooms are still to come, or may go on with the next page, is there without a count")
    func unread() throws {
        let rooms = Self.rooms.filter { !$0.room.hasPrefix("TR") }
        let directory = BuildingDirectory(rooms: rooms, isComplete: false, period: 2)

        let first = try #require(directory.buildings.first)
        #expect(first == .init(code: "TR", free: nil))
        #expect(directory.buildings.filter { $0.free == nil }.map(\.code) == ["TR", "T4"])
        #expect(directory.floors(of: "TR").isEmpty)
        #expect(!directory.nearby("T3").contains(first))
        #expect(BuildingDirectory(rooms: rooms, period: 2).buildings.map(\.code) == ["IB", "T4", "T3", "EE", "E1", "E2"])
    }
}

@MainActor
struct ClassStopTests {
    private static let wednesday = TaipeiTime.calendar.date(
        from: DateComponents(year: 2026, month: 10, day: 14, hour: 9)
    ) ?? .distantPast

    @Test("each block of a course is a stop at its periods and room, placed by the school's name")
    func stops() {
        let course = SDCourse(
            courseNo: "CS1001301",
            courseName: "計算機網路",
            classroom: "TR-214, Seminar 309",
            schedule: [3: ["1", "2", "6"]],
            classroomMap: ["3-1": "TR-214", "3-2": "TR-214", "3-6": "Seminar 309"]
        )
        let slots = CourseTimeSlot.meetingSlots(from: [course], on: Self.wednesday, isClassDay: { _ in true })

        let stops = ClassStop.stops(from: slots) { $0 == "Seminar 309" ? "TR-309" : $0 }

        #expect(stops.map(\.course) == ["計算機網路", "計算機網路"])
        #expect(stops.map(\.room) == ["TR-214", "Seminar 309"])
        #expect(stops.map(\.place?.floorLabel) == ["2F", "3F"])
        #expect(stops.map(\.firstPeriod) == [0, 5])
        #expect(stops.map(\.lastPeriod) == [1, 5])
    }

    @Test("a block that changes rooms halfway is a stop for each room")
    func aBlockThatChangesRoomsIsTwoStops() {
        let course = SDCourse(
            courseNo: "CS1001302",
            courseName: "作業系統",
            classroom: "TR-214, IB-305",
            schedule: [3: ["1", "2", "3", "4"]],
            classroomMap: ["3-1": "TR-214", "3-2": "TR-214", "3-3": "IB-305", "3-4": "IB-305"]
        )
        let slots = CourseTimeSlot.meetingSlots(from: [course], on: Self.wednesday, isClassDay: { _ in true })

        let stops = ClassStop.stops(from: slots) { $0 }

        #expect(stops.map(\.room) == ["TR-214", "IB-305"])
        #expect(stops.map(\.firstPeriod) == [0, 2])
        #expect(stops.map(\.lastPeriod) == [1, 3])
    }

    @Test("a block the school moved that day is a stop in the new room")
    func aMovedBlockStopsInItsNewRoom() throws {
        let course = SDCourse(
            courseNo: "CS1001303", courseName: "編譯器", classroom: "TR-214", schedule: [3: ["1", "2", "6"]]
        )
        let changes = try CourseChanges(json: JSONSerialization.data(withJSONObject: ["term": "1151", "changes": [
            ["id": 1, "course_no": "CS1001303", "kind": "room", "periods": ["1", "2"],
             "class_days": ["2026-10-14"], "room": "IB-305"],
        ]] as [String: Any]))
        let slots = CourseTimeSlot.meetingSlots(
            from: [course], on: Self.wednesday, isClassDay: { _ in true }, changes: changes
        )

        let stops = ClassStop.stops(from: slots) { $0 }

        #expect(stops.map(\.room) == ["IB-305", "TR-214"])
        #expect(stops.map(\.firstPeriod) == [0, 5])
    }

    @Test("a block the school moved to other hours that day is a stop at the periods it now meets")
    func aRetimedBlockStopsAtItsNewPeriods() throws {
        let course = SDCourse(
            courseNo: "CS1001304", courseName: "資料庫", classroom: "TR-214", schedule: [3: ["8"]]
        )
        let changes = try CourseChanges(json: JSONSerialization.data(withJSONObject: ["term": "1151", "changes": [
            ["id": 1, "course_no": "CS1001304", "kind": "start", "class_days": ["2026-10-14"], "start": "09:10"],
            ["id": 2, "course_no": "CS1001304", "kind": "end", "class_days": ["2026-10-14"], "end": "10:00"],
        ]] as [String: Any]))
        let slots = CourseTimeSlot.meetingSlots(
            from: [course], on: Self.wednesday, isClassDay: { _ in true }, changes: changes
        )

        let stops = ClassStop.stops(from: slots) { $0 }

        #expect(stops.map(\.room) == ["TR-214"])
        #expect(stops.map(\.firstPeriod) == [1])
        #expect(stops.map(\.lastPeriod) == [1])
    }

    @Test("a block shortened to one period keeps a stop for each of its rooms")
    func aShortenedBlockKeepsEveryRoom() throws {
        let course = SDCourse(
            courseNo: "CS1001306",
            courseName: "作業系統",
            classroom: "TR-214, IB-305",
            schedule: [3: ["1", "2", "3", "4"]],
            classroomMap: ["3-1": "TR-214", "3-2": "TR-214", "3-3": "IB-305", "3-4": "IB-305"]
        )
        let changes = try CourseChanges(json: JSONSerialization.data(withJSONObject: ["term": "1151", "changes": [
            ["id": 1, "course_no": "CS1001306", "kind": "start", "class_days": ["2026-10-14"], "start": "09:10"],
            ["id": 2, "course_no": "CS1001306", "kind": "end", "class_days": ["2026-10-14"], "end": "10:00"],
        ]] as [String: Any]))
        let slots = CourseTimeSlot.meetingSlots(
            from: [course], on: Self.wednesday, isClassDay: { _ in true }, changes: changes
        )

        let stops = ClassStop.stops(from: slots) { $0 }

        #expect(stops.map(\.room) == ["TR-214", "IB-305"])
        #expect(stops.map(\.firstPeriod) == [1, 1])
        #expect(stops.map(\.lastPeriod) == [1, 1])
    }

    @Test("a retimed block that changes rooms halfway keeps a stop for each room, in order")
    func aRetimedBlockKeepsItsRooms() throws {
        let course = SDCourse(
            courseNo: "CS1001305",
            courseName: "作業系統",
            classroom: "TR-214, IB-305",
            schedule: [3: ["1", "2", "3", "4"]],
            classroomMap: ["3-1": "TR-214", "3-2": "TR-214", "3-3": "IB-305", "3-4": "IB-305"]
        )
        let changes = try CourseChanges(json: JSONSerialization.data(withJSONObject: ["term": "1151", "changes": [
            ["id": 1, "course_no": "CS1001305", "kind": "start", "class_days": ["2026-10-14"], "start": "13:20"],
            ["id": 2, "course_no": "CS1001305", "kind": "end", "class_days": ["2026-10-14"], "end": "17:20"],
        ]] as [String: Any]))
        let slots = CourseTimeSlot.meetingSlots(
            from: [course], on: Self.wednesday, isClassDay: { _ in true }, changes: changes
        )

        let stops = ClassStop.stops(from: slots) { $0 }

        #expect(stops.map(\.room) == ["TR-214", "IB-305"])
        #expect(stops.map(\.firstPeriod) == [5, 7])
        #expect(stops.map(\.lastPeriod) == [6, 8])
    }
}
