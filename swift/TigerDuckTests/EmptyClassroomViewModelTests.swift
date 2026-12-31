import Defaults
import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
struct EmptyClassroomViewModelTests {
    private typealias Pages = ClassroomPageFixtures

    @MainActor
    private final class Account {
        let signIn = TestSignIn()
        var reads = 0
    }

    @MainActor
    private final class ClassTable {
        var courses: [SDCourse] = []
    }

    @MainActor
    private final class Now {
        var date: Date
        init(_ date: Date) { self.date = date }
    }

    @MainActor
    private struct Harness {
        let url = URL(string: "https://cour01.stub.invalid/\(UUID().uuidString)/classroom_usecondition.aspx")!
        let signIn = Account()
        let classTable = ClassTable()
        let now: Now
        let service: ClassroomUsageService
        let model: EmptyClassroomViewModel
        let newScreen: @MainActor () -> EmptyClassroomViewModel

        init(at time: Date, holiday: Holiday? = nil, daysAhead: Int = 0) {
            let now = Now(time)
            self.now = now
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            service = ClassroomUsageService(
                session: URLSession(configuration: config),
                queryURL: url,
                signIn: { _, _ in true },
                timeouts: (600, 600),
                now: { now.date }
            )
            let classTable = classTable
            let signIn = signIn
            let service = service
            newScreen = {
                let model = EmptyClassroomViewModel(
                    calendar: EmptyClassroomCalendar(
                        clock: { now.date },
                        holidays: { day in holiday.map { $0.contains(day) ? [$0] : [] } ?? [] },
                        isClassDay: { _ in true },
                        courses: { classTable.courses },
                        rawRoom: { $0 }
                    ),
                    loader: EmptyClassroomLoader(service: service, daysAhead: daysAhead)
                )
                model.loader.reader = {
                    signIn.reads += 1
                    return .init(credentials: .init(
                        studentId: "B00000000", password: "not-a-password", signIn: signIn.signIn.signIn
                    ))
                }
                return model
            }
            model = newScreen()
        }

        func serve(_ html: String, gate: SettingsAPIStub.ReplyGate? = nil) {
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(html.utf8), gate: gate), for: url)
        }

        func serveDay(_ rows: [String], gate: SettingsAPIStub.ReplyGate? = nil) {
            serve(Pages.page(campus: ""))
            serve(Pages.page(rows: rows), gate: gate)
        }

        var requestCount: Int { SettingsAPIStub.requests(for: url).count }
    }

    private static func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        TaipeiTime.calendar.date(
            from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        ) ?? .distantPast
    }

    private static func day(_ day: Int) -> Date { time(day, 0) }

    @Test("it opens on the period in progress, and after the last one on the next teaching day")
    func opening() {
        let wednesday = Harness(at: Self.time(14, 10, 5))
        wednesday.model.appear()
        #expect(wednesday.model.selectedDay == Self.day(14))
        #expect(wednesday.model.selectedPeriod == 2)

        let friday = Harness(at: Self.time(16, 23))
        friday.model.appear()
        #expect(friday.model.selectedDay == Self.day(19))
        #expect(friday.model.selectedPeriod == 0)
    }

    @Test("a weekend shows no data without asking the site")
    func weekend() {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.model.select(day: Self.day(17))

        #expect(harness.model.content == .noData)
        #expect(harness.requestCount == 0)
        #expect(harness.model.nextTeachingDay == Self.day(19))
    }

    @Test("a holiday shows its name and no rooms, without asking the site")
    func holiday() {
        let holiday = Holiday(id: 1, nameZh: "國慶日", nameEn: "National Day", start: Self.day(15), end: Self.day(15))
        let harness = Harness(at: Self.time(14, 22, 30), holiday: holiday)
        harness.model.appear()
        #expect(harness.model.selectedDay == Self.day(16))

        harness.model.select(day: Self.day(15))

        #expect(harness.model.content == .holiday(name: holiday.name()))
        #expect(harness.requestCount == 0)
    }

    @Test("the day's rooms show once read, and a day the site has no rooms for is no data")
    func rooms() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("TR-210", "cc..cc..cc...."), Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        #expect(harness.model.usage?.rooms.map(\.room) == ["TR-210", "IB-508"])
        #expect(harness.model.directory?.buildings.map(\.code) == ["TR", "IB"])

        harness.serveDay([])
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.model.content == .noData }
        #expect(harness.requestCount == 4)
    }

    @Test("a failed read shows the error, and a later pull that fails keeps the rooms on screen")
    func failures() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        harness.model.appear()
        try await waitUntil { harness.model.content == .failed(offline: false) }

        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.retry()
        try await waitUntil { harness.model.usage != nil }

        harness.serve(Pages.errorPage)
        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        await harness.model.refresh()
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])
    }

    @Test("the dot says how the site last answered, and a failed pull turns it with the rooms on screen")
    func siteStatus() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        #expect(harness.model.siteStatus == .unknown)
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        #expect(harness.model.siteStatus == .ok)

        harness.serve(Pages.errorPage)
        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        await harness.model.refresh()
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(harness.model.siteStatus == .failed)

        harness.service.forget()
        harness.model.accountChanged()
        #expect(harness.model.siteStatus == .unknown)
        #expect(harness.newScreen().siteStatus == .unknown)
    }

    @Test("an account change on a day the site is not asked about greys the dot as well")
    func accountChangeOnAWeekend() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        harness.model.select(day: Self.day(17))
        #expect(harness.model.siteStatus == .ok)

        harness.service.forget()
        harness.model.accountChanged()

        #expect(harness.model.siteStatus == .unknown)
    }

    @Test("a new screen shows how the site last answered, though it reads a kept day without asking")
    func aNewScreenKeepsTheStatus() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        harness.model.disappear()
        let requests = harness.requestCount

        let again = harness.newScreen()
        again.appear()
        #expect(again.siteStatus == .ok)
        try await waitUntil { !again.isReading }
        #expect(again.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(harness.requestCount == requests)
        #expect(again.siteStatus == .ok)
    }

    @Test("a new screen after a failed read shows the failure")
    func aNewScreenKeepsTheFailure() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        await harness.model.refresh()
        #expect(harness.model.siteStatus == .failed)
        harness.model.disappear()

        let again = harness.newScreen()
        again.appear()
        try await waitUntil { !again.isReading }
        #expect(again.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(again.siteStatus == .failed)
    }

    @Test("rooms kept from an earlier read leave the dot as the site last answered")
    func keptRoomsLeaveTheStatus() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        #expect(harness.model.siteStatus == .ok)

        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.model.content == .failed(offline: false) }
        #expect(harness.model.siteStatus == .failed)

        let requests = harness.requestCount
        harness.model.select(day: Self.day(14))
        try await waitUntil { !harness.model.isReading }
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(harness.requestCount == requests)
        #expect(harness.model.siteStatus == .failed)
    }

    @Test("the last sync is when the day on screen was read, which a failed pull leaves as it was")
    func lastSync() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        #expect(harness.model.syncedAt == nil)
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        let read = try #require(harness.model.syncedAt)
        #expect(read == harness.now.date)

        harness.serve(Pages.errorPage)
        for _ in 0..<4 { harness.serve(Pages.errorPage) }
        await harness.model.refresh()
        #expect(harness.model.syncedAt == read)

        harness.serveDay([])
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.model.content == .noData }
        #expect(harness.model.syncedAt == read)

        harness.model.select(day: Self.day(17))
        #expect(harness.model.syncedAt == nil)
        harness.model.select(day: Self.day(14))
        #expect(harness.model.syncedAt == read)
    }

    @Test("the dot spins while the day shown is read, off screen too, and stops once it is read")
    func reading() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        let gate = SettingsAPIStub.ReplyGate()
        Self.serveHeldWednesday(harness, gate: gate)
        harness.model.appear()
        #expect(harness.model.isReading)
        try await waitUntil { harness.requestCount == 2 }
        gate.open()
        try await waitUntil { harness.model.usage != nil }
        #expect(!harness.model.isReading)

        harness.model.select(day: Self.day(17))
        #expect(!harness.model.isReading)

        let held = SettingsAPIStub.ReplyGate()
        harness.serveDay([Pages.row("TR-209", "..............")], gate: held)
        harness.model.select(day: Self.day(15))
        #expect(harness.model.isReading)
        harness.model.disappear()
        #expect(harness.model.isReading)
        held.open()
        try await waitUntil { !harness.model.isReading }
    }

    @Test("an answer that arrives after the account changed is not shown")
    func anotherAccount() async {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.signIn.signIn.signOut()
        harness.serveDay([Pages.row("IB-508", "..............")])

        await harness.model.refresh()

        #expect(harness.model.content == .loading)
    }

    @Test("the user's classes follow the class table while the screen is open")
    func classesFollowTheClassTable() {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.model.appear()
        #expect(harness.model.classes.isEmpty)

        harness.classTable.courses = [SDCourse(
            courseNo: "CS1001301", courseName: "計算機網路", schedule: [3: ["1", "2"]],
            classroomMap: ["3-1": "TR-214", "3-2": "TR-214"]
        )]
        harness.model.reloadCourses()

        #expect(harness.model.classes.map(\.room) == ["TR-214"])
        #expect(harness.model.classes.map(\.lastPeriod) == [1])
    }

    @Test("a picked building is kept for the next visit, and an account change forgets it")
    func pickedBuilding() {
        let saved = Defaults[.emptyClassroomBuilding]
        defer { Defaults[.emptyClassroomBuilding, for: testSignIn] = saved }
        Defaults[.emptyClassroomBuilding, for: testSignIn] = nil
        let harness = Harness(at: Self.time(14, 10, 5))

        harness.model.buildings.pick("IB")
        #expect(harness.model.buildings.picked == "IB")
        #expect(Harness(at: Self.time(14, 10, 5)).model.buildings.picked == "IB")

        Defaults[.emptyClassroomBuilding, for: testSignIn] = nil
        harness.model.accountChanged()
        #expect(harness.model.buildings.picked == nil)
    }

    @Test("the buildings keep the order the user moved them into for the next visit")
    func movedBuildings() async throws {
        let saved = Defaults[.emptyClassroomBuildingOrder]
        defer { Defaults[.emptyClassroomBuildingOrder] = saved }
        Defaults[.emptyClassroomBuildingOrder] = []
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("TR-210", ".............."), Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }

        harness.model.buildings.move(in: ["TR", "IB"], from: [1], to: 0)

        #expect(harness.model.directory?.buildings.map(\.code) == ["IB", "TR"])
        #expect(harness.newScreen().buildings.order == ["IB", "TR", "T4", "T3", "EE", "E1", "E2"])

        Defaults[.emptyClassroomBuildingOrder] = ["E1", "TR", "MA", "IB"]
        let choice = harness.newScreen().buildings
        choice.move(in: ["TR", "IB", "T4"], from: [1], to: 0)
        #expect(choice.order == ["E1", "IB", "MA", "TR", "T4", "T3", "EE", "E2"])
    }

    private static func serveTwoPages(_ harness: Harness, second: SettingsAPIStub.ReplyGate) {
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(
            rows: [Pages.row("E1-306", ".............."), Pages.row("IB-508", "..............")], pager: Pages.firstOfTwoPages
        ))
        harness.serve(Pages.page(rows: [Pages.row("TR-617", "..............")], pager: Pages.secondOfTwoPages), gate: second)
    }

    @Test("the first page's rooms show while the rest are read, and a failure then leaves them")
    func roomsAsTheyArrive() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        let gate = SettingsAPIStub.ReplyGate()
        Self.serveTwoPages(harness, second: gate)
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }

        let directory = try #require(harness.model.directory)
        #expect(directory.buildings.first { $0.code == "TR" }?.free == nil)
        #expect(directory.buildings.first { $0.code == "E1" }?.free?.count == 1)
        #expect(harness.model.isReading)
        #expect(harness.model.syncedAt == nil)
        gate.open()
        try await waitUntil { harness.model.usage?.isComplete == true }
        #expect(harness.model.usage?.rooms.map(\.room) == ["E1-306", "IB-508", "TR-617"])

        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(rows: [Pages.row("IB-509", "..............")], pager: Pages.firstOfTwoPages))
        for _ in 0..<3 { harness.serve(Pages.errorPage) }
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.model.siteStatus == .failed }
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-509"])
        #expect(!harness.model.isReading)
    }

    @Test("a pull keeps the rooms on screen until all of the new ones are read")
    func aPullKeepsTheRooms() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("TR-210", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }

        let gate = SettingsAPIStub.ReplyGate()
        Self.serveTwoPages(harness, second: gate)
        let pull = Task { await harness.model.refresh() }
        try await waitUntil { harness.requestCount == 5 }
        #expect(harness.model.usage?.rooms.map(\.room) == ["TR-210"])
        gate.open()
        await pull.value
        #expect(harness.model.usage?.rooms.map(\.room) == ["E1-306", "IB-508", "TR-617"])
    }

    @Test("once a day is read the next teaching days are too, while the screen is open")
    func readsAhead() async throws {
        let harness = Harness(at: Self.time(15, 10, 5), daysAhead: 2)
        let monday = SettingsAPIStub.ReplyGate()
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.serveDay([Pages.row("TR-209", "..............")])
        harness.serveDay([Pages.row("TR-301", "..............")], gate: monday)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 6 }
        #expect(!harness.model.isReading)
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])

        harness.model.select(day: Self.day(19))
        #expect(harness.model.content == .loading)
        monday.open()
        try await waitUntil { harness.model.usage?.rooms.map(\.room) == ["TR-301"] }
        harness.model.select(day: Self.day(16))
        #expect(harness.model.usage?.rooms.map(\.room) == ["TR-209"])
        try await waitUntil { !harness.model.isReading }
        #expect(harness.requestCount == 6)
    }

    @Test("a pull on the day being read ahead starts its own read at once, and a day off ends the reading ahead")
    func aPullEndsTheReadingAhead() async throws {
        let harness = Harness(at: Self.time(14, 10, 5), daysAhead: 2)
        let held = SettingsAPIStub.ReplyGate()
        defer { held.open() }
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.serveDay([Pages.row("TR-209", "..............")], gate: held)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 4 }
        harness.model.select(day: Self.day(15))
        harness.serveDay([Pages.row("TR-301", "..............")])
        harness.serveDay([Pages.row("TR-302", "..............")], gate: held)
        await harness.model.refresh()
        #expect(harness.model.usage?.rooms.map(\.room) == ["TR-301"])
        try await waitUntil { harness.requestCount == 8 }

        harness.model.select(day: Self.day(17))
        held.open()
        harness.serveDay([Pages.row("TR-303", "..............")])
        _ = try await harness.service.usage(
            on: Self.day(19), isToday: false, force: true,
            credentials: .init(studentId: "B00000000", password: "not-a-password", signIn: harness.signIn.signIn.signIn)
        )
        #expect(harness.model.loader.kept(on: Self.day(16)) == nil)
    }

    @Test("rooms read over 12 hours ago show while they are read again, and not once that fails")
    func oldRoomsDoNotStandIn() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.select(day: Self.day(16))
        try await waitUntil { harness.model.usage != nil }

        harness.now.date = Self.time(15, 10, 5)
        let gate = SettingsAPIStub.ReplyGate()
        harness.serve(Pages.errorPage, gate: gate)
        for _ in 0..<3 { harness.serve(Pages.errorPage) }
        let pull = Task { await harness.model.refresh() }
        try await waitUntil { harness.requestCount == 3 }
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])
        gate.open()
        await pull.value
        #expect(harness.model.content == .failed(offline: false))
        #expect(harness.model.syncedAt == nil)
    }

    @Test("leaving the screen ends the reading ahead")
    func leavingEndsTheReadingAhead() async throws {
        let harness = Harness(at: Self.time(14, 10, 5), daysAhead: 2)
        let thursday = SettingsAPIStub.ReplyGate()
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.serveDay([Pages.row("TR-209", "..............")], gate: thursday)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 4 }

        harness.model.disappear()
        thursday.open()
        try await waitUntil { harness.model.loader.kept(on: Self.day(15)) != nil }
        for _ in 0..<20 { await Task.yield() }
        #expect(harness.requestCount == 4)
    }

    @Test("an account change off screen reads nothing until the screen shows again")
    func accountChangeOffScreen() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        harness.model.disappear()

        harness.service.forget()
        harness.model.accountChanged()
        #expect(harness.model.content == .loading)
        #expect(harness.signIn.reads == 1)

        harness.serveDay([Pages.row("TR-209", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage?.rooms.map(\.room) == ["TR-209"] }
        #expect(harness.signIn.reads == 2)
        #expect(harness.requestCount == 4)
    }

    @Test("an open room's sheet follows each read of the day and closes once a read lacks the room")
    func openRoomFollowsTheReads() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("TR-214", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        harness.model.open(room: try #require(harness.model.usage?.rooms.first))
        #expect(harness.model.openRoom?.isFree(at: 2) == true)

        harness.serveDay([Pages.row("TR-214", "..b...........")])
        await harness.model.refresh()
        #expect(harness.model.openRoom?.isFree(at: 2) == false)

        harness.serveDay([Pages.row("IB-508", "..............")])
        await harness.model.refresh()
        #expect(harness.model.openRoom == nil)

        harness.serveDay([Pages.row("TR-214", "..............")])
        await harness.model.refresh()
        #expect(harness.model.openRoom == nil)
    }

    @Test("an open room's sheet closes on another day, even one with the room, and on an account change")
    func openRoomCloses() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("TR-214", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        harness.serveDay([Pages.row("TR-214", "..............")])
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.model.usage != nil }
        harness.model.select(day: Self.day(14))
        let room = try #require(harness.model.usage?.rooms.first)

        harness.model.open(room: room)
        harness.model.select(day: Self.day(15))
        #expect(harness.model.usage?.rooms.map(\.room) == ["TR-214"])
        #expect(harness.model.openRoom == nil)

        harness.model.open(room: room)
        harness.model.accountChanged()
        #expect(harness.model.openRoom == nil)
    }

    @Test("a period chosen today moves to the current one at a later visit once it has ended")
    func endedPeriod() {
        let harness = Harness(at: Self.time(14, 8, 30))
        harness.model.appear()
        #expect(harness.model.selectedPeriod == 0)

        harness.model.disappear()
        harness.now.date = Self.time(14, 13, 40)
        harness.model.appear()
        #expect(harness.model.selectedDay == Self.day(14))
        #expect(harness.model.selectedPeriod == 5)

        harness.model.select(period: 9)
        harness.model.appear()
        #expect(harness.model.selectedPeriod == 9)
        harness.model.select(day: Self.day(15))
        harness.model.select(period: 0)
        harness.model.appear()
        #expect(harness.model.selectedDay == Self.day(15))
        #expect(harness.model.selectedPeriod == 0)

        harness.model.select(day: Self.day(14))
        harness.now.date = Self.time(14, 22, 30)
        harness.model.appear()
        #expect(harness.model.selectedDay == Self.day(15))
        #expect(harness.model.selectedPeriod == 0)
    }

    private static func serveHeldWednesday(_ harness: Harness, gate: SettingsAPIStub.ReplyGate) {
        harness.serveDay([Pages.row("IB-508", "..............")], gate: gate)
    }

    @Test("leaving the screen lets its read finish, and a return to the day shows it without another")
    func leavingKeepsTheRead() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        let gate = SettingsAPIStub.ReplyGate()
        Self.serveHeldWednesday(harness, gate: gate)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 2 }

        harness.model.disappear()
        harness.model.appear()
        gate.open()

        try await waitUntil { harness.model.usage != nil }
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(harness.requestCount == 2)
    }

    @Test("a new screen while the last one's read runs shows that read instead of starting another")
    func newScreenJoinsTheRead() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        let gate = SettingsAPIStub.ReplyGate()
        Self.serveHeldWednesday(harness, gate: gate)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 2 }

        harness.model.disappear()
        let screen = harness.newScreen()
        screen.appear()
        gate.open()

        try await waitUntil { screen.usage != nil }
        #expect(screen.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(harness.requestCount == 2)
    }

    @Test("a second appear while the day loads keeps that load")
    func repeatedAppearKeepsTheLoad() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        let gate = SettingsAPIStub.ReplyGate()
        Self.serveHeldWednesday(harness, gate: gate)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 2 }

        harness.model.appear()
        gate.open()

        try await waitUntil { harness.model.usage != nil }
        #expect(harness.model.usage?.rooms.map(\.room) == ["IB-508"])
        #expect(harness.requestCount == 2)
    }

    @Test("a day chosen while another loads shows its own rooms, and the first day's end changes nothing")
    func switchingDaysMidRead() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        let wednesday = SettingsAPIStub.ReplyGate()
        let thursday = SettingsAPIStub.ReplyGate()
        Self.serveHeldWednesday(harness, gate: wednesday)
        harness.model.appear()
        try await waitUntil { harness.requestCount == 2 }

        harness.serveDay([Pages.row("TR-209", "..............")], gate: thursday)
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.requestCount == 4 }
        #expect(harness.model.content == .loading)

        thursday.open()
        wednesday.open()
        try await waitUntil { harness.model.usage != nil }
        #expect(harness.model.usage?.rooms.map(\.room) == ["TR-209"])
        #expect(harness.model.selectedDay == Self.day(15))
    }

    @Test("a read ended by choosing another day leaves the dot as the site last answered")
    func endedReadKeepsTheDot() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }
        #expect(harness.service.siteStatus == .ok)

        let thursday = SettingsAPIStub.ReplyGate()
        let friday = SettingsAPIStub.ReplyGate()
        harness.serveDay([Pages.row("TR-209", "..............")], gate: thursday)
        harness.model.select(day: Self.day(15))
        try await waitUntil { harness.requestCount == 4 }

        harness.serveDay([Pages.row("TR-209", "..............")], gate: friday)
        harness.model.select(day: Self.day(16))
        try await waitUntil { harness.requestCount == 6 }
        #expect(harness.service.siteStatus == .ok)

        friday.open()
        thursday.open()
    }

    @Test("a return to the app reads the screen on view again, on today once the day shown has passed")
    func returnToTheApp() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serveDay([Pages.row("IB-508", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }

        harness.model.disappear()
        harness.now.date = Self.time(15, 8, 30)
        harness.model.returnToApp()
        #expect(harness.model.selectedDay == Self.day(14))
        #expect(harness.requestCount == 2)

        harness.serveDay([Pages.row("TR-209", "..............")])
        harness.model.appear()
        try await waitUntil { harness.model.usage?.rooms.map(\.room) == ["TR-209"] }

        harness.serveDay([Pages.row("TR-301", "..............")])
        harness.now.date = Self.time(16, 8, 30)
        harness.model.returnToApp()
        try await waitUntil { harness.model.usage?.rooms.map(\.room) == ["TR-301"] }
        #expect(harness.model.selectedDay == Self.day(16))
    }

    @Test("a building goes by the app's name for its code, and by the site's for a code it has none for")
    func buildingNames() async throws {
        let harness = Harness(at: Self.time(14, 10, 5))
        harness.serve(Pages.page(campus: ""))
        harness.serve(Pages.page(
            rows: [Pages.row("TR-214", ".............."), Pages.row("IA-501", "..............")],
            buildings: [("TR", "研揚大樓（舊名）"), ("IA", "醫揚大樓（舊名）"), ("QQ", "測試大樓")]
        ))
        harness.model.appear()
        try await waitUntil { harness.model.usage != nil }

        #expect(harness.model.buildingName("TR") == String(localized: "empty_classroom_building_tr"))
        #expect(harness.model.buildingName("IA") == String(localized: "empty_classroom_building_ia"))
        #expect(harness.model.buildingName("QQ") == "測試大樓")
        #expect(harness.model.buildingName("ZZ") == "ZZ")
    }

    @Test("today and tomorrow are named before the date")
    func dayLabels() {
        let harness = Harness(at: Self.time(14, 10, 5))
        let model = harness.model
        #expect(model.dayLabel(Self.day(14)) == "\(String(localized: "calendar_today")) \(Self.day(14).dayWeekdayString)")
        #expect(model.dayLabel(Self.day(15)) == "\(String(localized: "widget_tomorrow")) \(Self.day(15).dayWeekdayString)")
        #expect(model.dayLabel(Self.day(16)) == Self.day(16).dayWeekdayString)
        #expect(model.dayLabel(Self.day(16), spoken: true) == Self.day(16).spokenDay)
        #expect(model.days.count == 14)
        #expect(EmptyClassroomDayText.timeRange(of: 2) == TimeRange.text("10:20", "11:10"))
    }
}
