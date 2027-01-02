import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct PenPalRefreshTests {
    private static let ming = UUID(uuidString: "0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F")!
    private static let hua = UUID(uuidString: "1C7A3C1F-63D8-4C1D-AF10-7B2A5D2E3F40")!
    private static let now = Date(timeIntervalSince1970: 1_796_780_700)

    private struct Versions {
        var classTable = "a1", clubs = "0", assignments = "0"
    }

    private static func listed(
        _ id: UUID = ming, studentId: String = "B11300009", allows: [String: Bool] = [:], paused: Bool = false,
        versions: Versions = Versions()
    ) -> String {
        let allowed = ["latest_class_table": true, "past_class_tables": false, "clubs": false, "assignments": false].merging(allows) { $1 }
        let pausedBy = paused ? "\"them\"" : "null"
        let allowsMe = allowed.map { #""\#($0.key)": \#($0.value)"# }.sorted().joined(separator: ", ")
        return #"""
        {"id": "\#(id.uuidString.lowercased())", "student_id": "\#(studentId)", "name": "王小明",
         "paired_at": "2026-12-09T01:45:00.123456+00:00", "allows_me": {\#(allowsMe)},
         "i_allow": {"latest_class_table": true, "past_class_tables": false, "clubs": false, "assignments": false},
         "paused": \#(paused), "paused_by": \#(pausedBy),
         "versions": {"class_table": "\#(versions.classTable)", "clubs": "\#(versions.clubs)", "assignments": "\#(versions.assignments)"}}
        """#
    }

    private static func classTable(_ version: String = "a1", courses: [String] = ["CS1010001", "MA1010001"]) -> String {
        let rows = courses.map { ##"{"course_no": "\##($0)", "color": "#D35400"}"## }.joined(separator: ", ")
        return #"{"terms": [{"semester": "1151", "courses": [\#(rows)]}], "version": "\#(version)"}"#
    }

    @MainActor
    private final class Lookups {
        var asked: [[String]] = []
        var found: [SDCourse]?
    }

    @MainActor
    private final class Told {
        var reads: [(people: [UUID], requests: [UUID]?)] = []
    }

    private final class Clock: @unchecked Sendable {
        var now = PenPalRefreshTests.now
    }

    private final class World {
        let base = SettingsAPIStub.uniqueBaseURL()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PenPalRefreshTests-\(UUID().uuidString)", isDirectory: true)
        let list: ImportedClassTableStore
        let preferences: PenPalPreferences
        let refresh: PenPalRefresh
        let lookups: Lookups
        let clock = Clock()
        let told: Told

        @MainActor
        init() {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            let lookups = Lookups(), told = Told()
            self.lookups = lookups
            self.told = told
            list = ImportedClassTableStore(
                fileURL: folder.appendingPathComponent("imported_class_tables.json"), signedInStudentId: { "B11300000" }
            )
            preferences = PenPalPreferences(list: list, now: { PenPalRefreshTests.now })
            refresh = PenPalRefresh(
                list: list, preferences: preferences,
                client: PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" }),
                listRead: { [told] people, requests, _ in told.reads.append((people.map(\.id), requests)) },
                now: { [clock] in clock.now }, currentTerm: { "1151" }, classTerm: { "1151" },
                lookUpTerm: { [lookups] _, courseNos in
                    lookups.asked.append(courseNos)
                    return lookups.found
                }
            )
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func url(_ path: String) -> URL { URL(string: base.absoluteString + path)! }

        func path(_ id: UUID, _ rest: String = "") -> String { "/pen-pals/\(id.uuidString.lowercased())\(rest)" }

        func answer(_ path: String, status: Int = 200, _ json: String = "", etag: String? = nil, gate: SettingsAPIStub.ReplyGate? = nil) {
            SettingsAPIStub.enqueue(
                .init(statusCode: status, body: Data(json.utf8), headerFields: etag.map { ["ETag": $0] } ?? [:], gate: gate),
                for: url(path)
            )
        }

        func list(_ penPals: [String], etag: String) {
            answer("/pen-pals", #"{"pen_pals": [\#(penPals.joined(separator: ", "))], "version": "v"}"#, etag: etag)
        }

        func requests(_ path: String) -> [URLRequest] { SettingsAPIStub.requests(for: url(path)) }

        func waitForRequest(_ path: String) async throws {
            for _ in 0..<2_000 where requests(path).isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            try #require(!requests(path).isEmpty)
        }

        @MainActor
        var penPal: ImportedPerson.PenPal? { list.people.first { $0.penPal != nil }?.penPal }
    }

    private static func withSyncOn(_ body: (World) async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
            let syncWasOn = Defaults[.cloudSyncEnabled]
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            defer {
                Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
                Defaults[.cloudSyncEnabled, for: testSignIn] = syncWasOn
            }
            try await body(World())
        }
    }

    @Test("a new pen pal joins the list with their class table, and an unchanged list is one request")
    func aNewPenPalAndA304() async throws {
        try await Self.withSyncOn { world in
            world.list([Self.listed()], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer("/pen-pals", status: 304)

            await world.refresh.refresh(for: testSignIn)
            await world.refresh.refresh(for: testSignIn)

            let person = try #require(world.list.people.first)
            #expect(world.list.people.count == 1)
            #expect((person.id, person.studentId, person.nickname) == (Self.ming, "B11300009", "王小明"))
            #expect(person.terms.map(\.semester) == ["1151"])
            #expect(person.terms.first?.courseNos == ["CS1010001", "MA1010001"])
            #expect(person.penPal?.colors == ["1151": ["CS1010001": "#D35400", "MA1010001": "#D35400"]])
            #expect(person.penPal?.applied.classTable == "a1")
            #expect(world.list.penPalsETag == "\"v1\"")
            #expect(world.requests("/pen-pals").map { $0.value(forHTTPHeaderField: "If-None-Match") } == [nil, "\"v1\""])
            #expect(world.requests(world.path(Self.ming, "/class-table")).count == 1)
            #expect(world.told.reads.map(\.people) == [[Self.ming], [Self.ming]])
            #expect(world.told.reads.map(\.requests) == [[], nil])
            #expect(world.requests(world.path(Self.ming, "/clubs")).isEmpty)
            #expect(world.requests(world.path(Self.ming, "/assignments")).isEmpty)
        }
    }

    @Test("only the read whose version changed is made, and it records the version the answer names")
    func oneChangedVersion() async throws {
        try await Self.withSyncOn { world in
            let allows = ["clubs": true]
            world.list([Self.listed(allows: allows, versions: Versions(clubs: "b1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.ming, "/clubs"), ##"{"clubs": [{"id": 93, "color": "#2ECC71"}], "version": "b1"}"##)
            await world.refresh.refresh(for: testSignIn)

            world.list([Self.listed(allows: allows, versions: Versions(clubs: "b2"))], etag: "\"v2\"")
            world.answer(world.path(Self.ming, "/clubs"), ##"{"clubs": [{"id": 93, "color": "#2ECC71"}, {"id": 33, "color": null}], "version": "b3"}"##)
            await world.refresh.refresh(for: testSignIn)

            #expect(world.penPal?.clubs.map(\.id) == [93, 33])
            #expect(world.penPal?.applied.clubs == "b3")
            #expect(world.requests(world.path(Self.ming, "/class-table")).count == 1)
            #expect(world.requests(world.path(Self.ming, "/clubs")).count == 2)
        }
    }

    @Test("a read that failed is tried again after the list answers that it has not changed")
    func aFailedReadIsRetriedAfterA304() async throws {
        try await Self.withSyncOn { world in
            world.list([Self.listed()], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), status: 500, #"{"error": "internal", "message": "?"}"#)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.list.people.first?.terms.isEmpty == true)
            #expect(world.penPal?.applied.classTable == nil)

            world.answer("/pen-pals", status: 304)
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            await world.refresh.refresh(for: testSignIn)

            #expect(world.list.people.first?.terms.first?.courseNos == ["CS1010001", "MA1010001"])
            let reloaded = ImportedClassTableStore(
                fileURL: world.folder.appendingPathComponent("imported_class_tables.json"), signedInStudentId: { "B11300000" }
            )
            #expect(reloaded.people.first?.penPal?.applied.classTable == "a1")
        }
    }

    @Test("an answer that arrives after its switch was turned off is not kept")
    func aLateAnswerAfterTheSwitchWentOff() async throws {
        try await Self.withSyncOn { world in
            let gate = SettingsAPIStub.ReplyGate()
            world.list([Self.listed(allows: ["clubs": true], versions: Versions(clubs: "b1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.ming, "/clubs"), ##"{"clubs": [{"id": 93, "color": null}], "version": "b1"}"##, gate: gate)

            let running = Task { await world.refresh.refresh(for: testSignIn) }
            try await world.waitForRequest(world.path(Self.ming, "/clubs"))
            world.list.update(for: testSignIn) { $0[0].penPal?.allowsMe.clubs = false }
            gate.open()
            await running.value

            #expect(world.penPal?.clubs.isEmpty == true)
            #expect(world.penPal?.applied.clubs == nil)
        }
    }

    @Test("TigerSync turned off while a read is out keeps its answer out and sends no further read")
    func tigerSyncTurnedOffMidRun() async throws {
        try await Self.withSyncOn { world in
            let gate = SettingsAPIStub.ReplyGate()
            world.list([Self.listed(allows: ["clubs": true], versions: Versions(clubs: "b1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable(), gate: gate)

            let running = Task { await world.refresh.refresh(for: testSignIn) }
            try await world.waitForRequest(world.path(Self.ming, "/class-table"))
            Defaults[.cloudSyncEnabled, for: testSignIn] = false
            gate.open()
            await running.value

            #expect(world.list.people.first?.terms.isEmpty == true)
            #expect(world.penPal?.applied.classTable == nil)
            #expect(world.requests(world.path(Self.ming, "/clubs")).isEmpty)
        }
    }

    @Test("a withdrawn switch drops the clubs with their version, so the same clubs allowed again are read again")
    func aWithdrawnSwitch() async throws {
        try await Self.withSyncOn { world in
            let clubs = ##"{"clubs": [{"id": 93, "color": null}], "version": "b1"}"##
            world.list([Self.listed(allows: ["clubs": true], versions: Versions(clubs: "b1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.ming, "/clubs"), clubs)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.penPal?.clubs.map(\.id) == [93])

            world.list([Self.listed()], etag: "\"v2\"")
            await world.refresh.refresh(for: testSignIn)
            #expect(world.penPal?.clubs.isEmpty == true)
            #expect(world.penPal?.applied.clubs == nil)

            world.list([Self.listed(allows: ["clubs": true], versions: Versions(clubs: "b1"))], etag: "\"v3\"")
            world.answer(world.path(Self.ming, "/clubs"), clubs)
            await world.refresh.refresh(for: testSignIn)

            #expect(world.penPal?.clubs.map(\.id) == [93])
            #expect(world.requests(world.path(Self.ming, "/clubs")).count == 2)
        }
    }

    @Test("clubs kept from another build are dropped when their read is refused")
    func clubsAnotherBuildReadAreRefused() async throws {
        try await Self.withSyncOn { world in
            world.list([Self.listed(allows: ["clubs": true], versions: Versions(clubs: "b1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.ming, "/clubs"), ##"{"clubs": [{"id": 93, "color": null}], "version": "b1"}"##)
            await world.refresh.refresh(for: testSignIn)
            world.list.update(for: testSignIn) { $0[0].penPal?.applied = .init() }

            world.answer("/pen-pals", status: 304)
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.ming, "/clubs"), status: 403, #"{"error": "not_allowed", "message": "Not allowed."}"#)
            await world.refresh.refresh(for: testSignIn)

            #expect(world.penPal?.applied.classTable == "a1")
            #expect(world.penPal?.clubs.isEmpty == true)
        }
    }

    @Test("paused keeps the class table last read and drops the clubs and the assignments; no longer shared drops the class table too")
    func pausedAndUnshared() async throws {
        try await Self.withSyncOn { world in
            let all = ["clubs": true, "assignments": true]
            world.list([Self.listed(allows: all, versions: Versions(clubs: "b1", assignments: "c1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.ming, "/clubs"), ##"{"clubs": [{"id": 93, "color": null}], "version": "b1"}"##)
            world.answer(world.path(Self.ming, "/assignments"), #"""
            {"assignments": [{"id": 4411, "semester": "1151", "course_no": "CS1010001", "title": "HW 3",
              "due_at": "2026-12-20T15:59:00+00:00", "cutoff_at": null, "description": "Read chapter 5.", "done": false}], "version": "c1"}
            """#)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.refresh.assignments[Self.ming]?.items.map(\.id) == [4411])
            #expect(world.penPal?.clubs.map(\.id) == [93])

            world.list([Self.listed(allows: all, paused: true, versions: Versions(classTable: "0"))], etag: "\"v2\"")
            await world.refresh.refresh(for: testSignIn)

            #expect(world.penPal?.paused == true)
            #expect(world.list.people.first?.terms.first?.courseNos == ["CS1010001", "MA1010001"])
            #expect(world.penPal?.applied.classTable == "a1")
            #expect(world.penPal?.clubs.isEmpty == true)
            #expect(world.refresh.assignments.isEmpty)

            let unshared = all.merging(["latest_class_table": false]) { $1 }
            world.list([Self.listed(allows: unshared, versions: Versions(classTable: "0", clubs: "b1"))], etag: "\"v3\"")
            world.answer(world.path(Self.ming, "/clubs"), ##"{"clubs": [{"id": 93, "color": null}], "version": "b1"}"##)
            await world.refresh.refresh(for: testSignIn)

            #expect(world.list.people.first?.terms.isEmpty == true)
            #expect(world.penPal?.colors.isEmpty == true)
            #expect(world.penPal?.applied.classTable == nil)
            #expect(world.penPal?.clubs.map(\.id) == [93])
            #expect(world.requests(world.path(Self.ming, "/class-table")).count == 1)
            #expect(world.requests(world.path(Self.ming, "/assignments")).count == 1)

            world.list([Self.listed(allows: unshared, versions: Versions(classTable: "0", clubs: "b2"))], etag: "\"v4\"")
            world.answer(world.path(Self.ming, "/clubs"), status: 403, #"{"error": "not_allowed", "message": "Not allowed."}"#)
            await world.refresh.refresh(for: testSignIn)

            #expect(world.penPal?.clubs.isEmpty == true)
            #expect(world.penPal?.applied.clubs == nil)
        }
    }

    @Test("the class tables of a switch turned off go at once, also when the rest cannot be read", arguments: [true, false])
    func oneSwitchTurnedOff(latest: Bool) async throws {
        try await Self.withSyncOn { world in
            let both = ["latest_class_table": true, "past_class_tables": true, "assignments": true]
            let terms = ["1151", "1142"].map { ##"{"semester": "\##($0)", "courses": [{"course_no": "CS1010001", "color": "#D35400"}]}"## }
            world.list([Self.listed(allows: both, versions: Versions(assignments: "c1"))], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), #"{"terms": [\#(terms.joined(separator: ","))], "version": "a1"}"#)
            world.answer(world.path(Self.ming, "/assignments"), #"{"assignments": [], "version": "c1"}"#)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.list.people.first?.terms.map(\.semester) == ["1151", "1142"])
            #expect(world.refresh.assignments[Self.ming] != nil)

            let off = both.merging([latest ? "latest_class_table" : "past_class_tables": false]) { $1 }
            let kept = latest ? "1142" : "1151"
            world.list([Self.listed(allows: off, versions: Versions(classTable: "a2", assignments: "c2"))], etag: "\"v2\"")
            world.answer(world.path(Self.ming, "/class-table"), status: 503)
            world.answer(world.path(Self.ming, "/assignments"), status: 503)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.list.people.first?.terms.map(\.semester) == [kept])
            #expect(world.penPal.map { Array($0.colors.keys) } == [kept])
            #expect(world.refresh.assignments.isEmpty)

            world.answer("/pen-pals", status: 304)
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable("a2"))
            world.answer(world.path(Self.ming, "/assignments"), #"{"assignments": [], "version": "c2"}"#)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.penPal?.applied.classTable == "a2")
            #expect(world.refresh.assignments[Self.ming]?.version == "c2")

            world.list([Self.listed(allows: off.merging(["clubs": true]) { $1 }, versions: Versions(classTable: "a2", assignments: "c3"))], etag: "\"v3\"")
            world.answer(world.path(Self.ming, "/assignments"), status: 503)
            await world.refresh.refresh(for: testSignIn)
            #expect(world.refresh.assignments[Self.ming]?.version == "c2", "clubs say nothing about the terms")
        }
    }

    @Test("a pairing that ended while shown leaves the list, the screen and what the widgets read")
    func anEndedPairingWhileShown() async throws {
        try await Self.withSyncOn { world in
            world.list([Self.listed(), Self.listed(Self.hua, studentId: "B11300010")], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())
            world.answer(world.path(Self.hua, "/class-table"), Self.classTable())
            await world.refresh.refresh(for: testSignIn)
            world.list.show(Self.ming)
            let revision = world.list.revision

            world.list([Self.listed(Self.hua, studentId: "B11300010")], etag: "\"v2\"")
            await world.refresh.refresh(for: testSignIn)

            #expect(world.list.people.map(\.id) == [Self.hua])
            #expect(world.list.shownPersonID == nil)
            #expect(world.list.revision != revision)
        }
    }

    @Test("an imported class table of a pen pal becomes the pen pal in its place and still shown, and a name another device gave since wins")
    func anImportBecomesThePenPal() async throws {
        try await Self.withSyncOn { world in
            let term = ClassTableShareCode.Term(semester: "1142", courseNos: ["EE1010002"])
            func code(_ studentId: String) -> ClassTableShareCode {
                ClassTableShareCode(format: .tigerDuck, studentId: studentId, sharedAt: nil, terms: [term])
            }
            let first = try #require(world.list.add(code("B11300001"), nickname: "First", courses: [:], for: testSignIn))
            let copy = try #require(world.list.add(code("B11300009"), nickname: "阿明", courses: [:], for: testSignIn))
            let last = try #require(world.list.add(code("B11300002"), nickname: "Last", courses: [:], for: testSignIn))
            world.list.move(copy.id, to: .other, before: nil, for: testSignIn)
            world.list.move(last.id, to: .other, before: nil, for: testSignIn)
            world.list.show(copy.id)
            world.list([Self.listed()], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), Self.classTable())

            await world.refresh.refresh(for: testSignIn)

            #expect(world.list.people.map(\.id) == [first.id, Self.ming, last.id])
            #expect(world.list.people.map(\.importID) == [nil, copy.id, nil])
            #expect(world.list.people.map(\.nickname) == ["First", "阿明", "Last"])
            #expect(world.list.people[1].placement == .other)
            #expect(world.list.people[1].terms.map(\.semester) == ["1151"])
            #expect(world.list.shownPersonID == Self.ming)
            #expect(world.preferences.stored.penPals[PenPalsDocument.key(Self.ming)]?.nickname?.value == "阿明")
            #expect(world.preferences.stored.penPals[PenPalsDocument.key(Self.ming)]?.section?.value == "other")
            #expect(world.preferences.hasUnsentChanges)

            let later = DocumentStamp(Self.now.addingTimeInterval(60))
            let named = PenPalsDocument(penPals: [PenPalsDocument.key(Self.ming): .init(nickname: .init(value: "小明", at: later))])
            world.preferences.adopt(named, for: testSignIn)

            #expect(world.list.people[1].nickname == "小明")
            #expect(world.list.people[1].placement == .other)
        }
    }

    @Test("the current term's missing courses are looked up once per class table read, again after a failure, and keep the details held")
    func theCurrentTermIsLookedUp() async throws {
        try await Self.withSyncOn { world in
            func table(_ version: String, _ numbers: [String]) -> String {
                let rows = numbers.map { ##"{"course_no": "\##($0)", "color": \##($0 == "CS1010001" ? "\"#D35400\"" : "null")}"## }
                return ##"""
                {"terms": [{"semester": "1151", "courses": [\##(rows.joined(separator: ", "))]},
                           {"semester": "1142", "courses": [{"course_no": "EE1010002", "color": null}]}], "version": "\##(version)"}
                """##
            }
            func refresh() async {
                await world.refresh.refresh(for: testSignIn)
                await world.refresh.courses.running?.value
            }
            world.list([Self.listed()], etag: "\"v1\"")
            world.answer(world.path(Self.ming, "/class-table"), table("a1", ["CS1010001", "XX0000000"]))
            world.answer("/pen-pals", status: 304)
            world.answer("/pen-pals", status: 304)

            await refresh()
            #expect(world.lookups.asked == [["CS1010001", "XX0000000"]])
            #expect(world.list.people.first?.courses(in: "1151").isEmpty == true)

            world.lookups.found = [SDCourse(courseNo: "CS1010001", courseName: "資料結構", semester: "1151")]
            await refresh()
            await refresh()

            #expect(world.lookups.asked.count == 2)
            let course = try #require(world.list.people.first?.courses(in: "1151").first)
            #expect(course.courseName == "資料結構")
            #expect(course.ownerColorHex == 0xD35400)
            #expect(world.list.people.first?.lacksDetails(in: "1151") == true)
            #expect(world.list.people.first?.courses(in: "1142").isEmpty == true)

            world.clock.now = Self.now.addingTimeInterval(60)
            world.lookups.found = [SDCourse(courseNo: "MA1010001", courseName: "微積分", semester: "1151")]
            world.list([Self.listed(versions: Versions(classTable: "a2"))], etag: "\"v2\"")
            world.answer(world.path(Self.ming, "/class-table"), table("a2", ["CS1010001", "XX0000000", "MA1010001"]))
            await refresh()

            #expect(world.lookups.asked.last == ["XX0000000", "MA1010001"])
            let courses = try #require(world.list.people.first?.courses(in: "1151"))
            #expect(courses.map(\.courseName) == ["資料結構", "微積分"])
            #expect(courses.last?.ownerColorHex == ColorState.unassignedHex(for: "MA1010001", palette: TigerDuckTheme.coursePaletteHexes))
        }
    }

    @Test("a drawn term without details is looked up, again after a failure and then no more; an imported class table's is left alone")
    func aDrawnTermIsLookedUp() async throws {
        let world = World()
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)
        let terms = [ImportedPerson.Term(semester: "1142", courseNos: ["EE1010002", "XX0000000"], courses: [])]
        let penPal = ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: "阿明", importedAt: Self.now, sharedAt: nil, terms: terms,
            penPal: ImportedPerson.PenPal(name: nil, pairedAt: Self.now, allowsMe: allows, iAllow: allows)
        )
        let copy = ImportedPerson(id: UUID(), studentId: "B11300010", nickname: "Copy", importedAt: Self.now, sharedAt: nil, terms: terms)
        world.list.update(for: testSignIn) { $0 = [penPal, copy] }
        let drawn = world.list.shownTable

        await world.refresh.courses.lookUp(copy.id, in: "1142", for: testSignIn).value
        #expect(world.lookups.asked.isEmpty)

        await world.refresh.courses.lookUp(penPal.id, in: "1142", for: testSignIn).value
        #expect(world.lookups.asked.count == 1)
        #expect(world.list.shownTable == drawn)

        world.lookups.found = [SDCourse(courseNo: "EE1010002", courseName: "電路學", semester: "1142")]
        await world.refresh.courses.lookUp(penPal.id, in: "1142", for: testSignIn).value
        await world.refresh.courses.lookUp(penPal.id, in: "1142", for: testSignIn).value

        #expect(world.lookups.asked.count == 2)
        #expect(world.list.shownTable != drawn)
        #expect(world.list.people.first?.courses(in: "1142").map(\.courseName) == ["電路學"])
    }

    @Test("nothing is read while TigerSync is off, for the demo account, or for a sign-in that ended")
    func nothingIsReadWhenItMustNot() async throws {
        try await Self.withSyncOn { world in
            await world.refresh.refresh(for: endedTestSignIn)
            Defaults[.cloudSyncEnabled, for: testSignIn] = false
            await world.refresh.refresh(for: testSignIn)

            #expect(SettingsAPIStub.requests(under: world.base).isEmpty)
            #expect(world.list.people.isEmpty)
        }
    }
}
