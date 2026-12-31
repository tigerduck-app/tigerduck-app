import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct ImportedClassTableStoreTests {
    private typealias Term = ClassTableShareCode.Term

    private final class Folder {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImportedClassTableStoreTests-\(UUID().uuidString)", isDirectory: true)
        var file: URL { url.appendingPathComponent("imported_class_tables.json") }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private final class Account {
        var studentId: String? = "B11300000"
    }

    private static func store(_ folder: Folder, _ account: Account = Account()) -> ImportedClassTableStore {
        ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { account.studentId })
    }

    private static func code(_ studentId: String?, _ terms: [Term], sharedAt: Date? = nil) -> ClassTableShareCode {
        ClassTableShareCode(format: studentId == nil ? .tat2 : .tigerDuck, studentId: studentId, sharedAt: sharedAt, terms: terms)
    }

    private static let fall = Term(semester: "1151", courseNos: ["CS1010001", "MA1010001"])
    private static let spring = Term(semester: "1142", courseNos: ["EE1010002"])

    @Test("a person's terms list newest first, a padded year before 100 last")
    func termsNewestFirst() {
        let person = ImportedPerson(
            id: UUID(), studentId: nil, nickname: "Hua", importedAt: Date(), sharedAt: nil,
            terms: ["99 1", "1001", "100H"].map { ImportedPerson.Term(semester: $0, courseNos: [], courses: []) }
        )

        #expect(person.semesters == ["100H", "1001", "99 1"])
    }

    @Test("people stay in the order they were imported")
    func importOrder() {
        let folder = Folder()
        let store = Self.store(folder)

        store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)
        store.add(Self.code("B11300002", [Self.fall]), nickname: "B11300002", courses: [:], for: testSignIn)
        store.add(Self.code(nil, [Self.spring]), nickname: "Hua", courses: [:], for: testSignIn)

        #expect(store.people.map(\.nickname) == ["Ming", "B11300002", "Hua"])
        #expect(store.hasImportedClassTables)
    }

    @Test("importing a student ID again replaces its terms and keeps its nickname, entry and place")
    func reimportReplacesTerms() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let first = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn)
        let sharedAt = Date(timeIntervalSince1970: 1_791_871_500)

        let again = store.add(
            Self.code("B11300001", [Self.spring], sharedAt: sharedAt), nickname: "Someone else",
            courses: ["1142": [SDCourse(courseNo: "EE1010002", courseName: "Circuits")]], for: testSignIn
        )

        #expect(store.people.map(\.nickname) == ["Ming", "Hua"])
        #expect(again?.id == first.id)
        let replaced = try #require(store.person(withStudentId: "B11300001"))
        #expect(replaced.id == first.id)
        #expect(replaced.sharedAt == sharedAt)
        #expect(replaced.terms.map(\.semester) == ["1142"])
        #expect(replaced.terms.first?.courseNos == ["EE1010002"])
        #expect(replaced.terms.first?.courses.map(\.courseName) == ["Circuits"])
    }

    @Test("a new person needs a nickname, and a code without a student ID is always a new person")
    func nicknameRequired() {
        let folder = Folder()
        let store = Self.store(folder)

        #expect(store.add(Self.code("B11300001", [Self.fall]), nickname: "  \n", courses: [:], for: testSignIn) == nil)
        store.add(Self.code(nil, [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)
        store.add(Self.code(nil, [Self.fall]), nickname: " Ming ", courses: [:], for: testSignIn)

        #expect(store.people.map(\.nickname) == ["Ming", "Ming"])
    }

    @Test("rename changes the nickname but not to a blank one, and delete removes the person")
    func renameAndDelete() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        let hua = try #require(store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn))

        store.rename(ming.id, to: " Xiao Ming ", for: testSignIn)
        store.rename(hua.id, to: " ", for: testSignIn)
        #expect(store.people.map(\.nickname) == ["Xiao Ming", "Hua"])

        store.delete(ming.id, for: testSignIn)
        #expect(store.people.map(\.id) == [hua.id])
    }

    @Test("deleting the shown person shows the user's own class table again, as a relaunch does")
    func shownPersonFallsBack() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        let hua = try #require(store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn))

        store.show(hua.id)
        store.show(UUID())
        #expect(store.shownPerson?.id == hua.id)
        #expect(Self.store(folder).shownPersonID == nil)

        store.delete(ming.id, for: testSignIn)
        #expect(store.shownPersonID == hua.id)
        store.delete(hua.id, for: testSignIn)
        #expect(store.shownPersonID == nil)
        #expect(store.shownPerson == nil)
    }

    @Test("each next class table is the next person in import order, then the user's own again")
    func showNextCycles() throws {
        let folder = Folder()
        let store = Self.store(folder)
        store.showNext()
        #expect(store.shownPersonID == nil)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        let hua = try #require(store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn))

        store.showNext()
        #expect(store.shownPersonID == ming.id)
        store.showNext()
        #expect(store.shownPersonID == hua.id)
        store.showNext()
        #expect(store.shownPersonID == nil)
    }

    @Test("going back shows the class table before the current one, or the next one with none to go back to")
    func showPreviousSwapsBack() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        let hua = try #require(store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn))

        store.showPrevious()
        #expect(store.shownPersonID == ming.id)
        store.showPrevious()
        #expect(store.shownPersonID == nil)

        store.show(hua.id)
        store.showPrevious()
        #expect(store.shownPersonID == nil)
        store.showPrevious()
        #expect(store.shownPersonID == hua.id)

        store.show(nil)
        store.delete(hua.id, for: testSignIn)
        store.showPrevious()
        #expect(store.shownPersonID == ming.id)
    }

    @Test("a new lookup replaces one term's course details, keeps the rest, and moves the shown table")
    func updateCourses() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let sharedAt = Date(timeIntervalSince1970: 1_791_871_500)
        let importedAt = Date(timeIntervalSince1970: 1_791_900_000)
        let ming = try #require(store.add(
            Self.code("B11300001", [Self.fall, Self.spring], sharedAt: sharedAt), nickname: "Ming",
            courses: ["1142": [SDCourse(courseNo: "EE1010002", courseName: "Circuits")]], importedAt: importedAt, for: testSignIn
        ))
        store.show(ming.id)
        let before = store.shownTable

        store.updateCourses(
            ming.id, semester: "1151", courseNos: Self.fall.courseNos,
            courses: [SDCourse(courseNo: "CS1010001", courseName: "Data Structures", classroom: "TR-313")],
            importedAt: ming.importedAt, for: testSignIn
        )
        store.updateCourses(
            UUID(), semester: "1151", courseNos: Self.fall.courseNos, courses: [], importedAt: ming.importedAt, for: testSignIn
        )

        #expect(store.shownTable != before)
        for person in [try #require(store.people.first), try #require(Self.store(folder).people.first)] {
            #expect(person.id == ming.id)
            #expect(person.nickname == "Ming")
            #expect(person.importedAt == importedAt)
            #expect(person.sharedAt == sharedAt)
            #expect(person.terms.map(\.courseNos) == [["CS1010001", "MA1010001"], ["EE1010002"]])
            #expect(person.courses(in: "1151").map(\.classroom) == ["TR-313"])
            #expect(person.courses(in: "1142").map(\.courseName) == ["Circuits"])
        }
    }

    @Test("a lookup that ran for the codes before a new import of the term leaves the new import alone")
    func updateCoursesAfterReimport() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        let reimported = Term(semester: "1151", courseNos: ["GE1010001"])
        store.add(
            Self.code("B11300001", [reimported]), nickname: "Ming",
            courses: ["1151": [SDCourse(courseNo: "GE1010001", courseName: "Art")]], for: testSignIn
        )
        let shown = store.shownTable

        store.updateCourses(
            ming.id, semester: "1151", courseNos: Self.fall.courseNos,
            courses: [SDCourse(courseNo: "CS1010001", courseName: "Data Structures")], importedAt: ming.importedAt, for: testSignIn
        )

        let person = try #require(store.people.first)
        #expect(person.terms.map(\.courseNos) == [["GE1010001"]])
        #expect(person.courses(in: "1151").map(\.courseName) == ["Art"])
        #expect(store.shownTable == shown)
    }

    @Test("importing the shown person again moves the shown table")
    func reimportMovesTheShownTable() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(
            Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:],
            importedAt: Date(timeIntervalSince1970: 1_791_900_000), for: testSignIn
        ))
        store.show(ming.id)
        let before = store.shownTable

        store.add(
            Self.code("B11300001", [Self.spring]), nickname: "Ming", courses: [:],
            importedAt: Date(timeIntervalSince1970: 1_791_990_000), for: testSignIn
        )

        #expect(store.shownTable.personID == ming.id)
        #expect(store.shownTable != before)
    }

    @Test("someone's class table opens on the wanted term when they shared it, else on the nearest they did")
    func termToOpenOn() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(
            Self.code("B11300001", [Self.spring, Self.fall, Term(semester: "114H", courseNos: ["PE1010001"])]),
            nickname: "Ming", courses: [:], for: testSignIn
        ))

        #expect(ming.semesters == ["1151", "114H", "1142"])
        #expect(ming.semester(nearest: "1142") == "1142")
        #expect(ming.semester(nearest: "1141") == "1142")
        #expect(ming.semester(nearest: "1152") == "1151")
    }

    @Test("a new store reads back everything the last one kept")
    func persistence() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let importedAt = Date(timeIntervalSince1970: 1_791_900_000.5)
        let sharedAt = Date(timeIntervalSince1970: 1_791_871_500)
        let course = SDCourse(
            courseNo: "CS1010001", courseName: "資料結構", instructor: "Teacher", credits: 3, classroom: "TR-313",
            schedule: [2: ["3", "4"]], semester: "1151", classroomMap: ["2-3": "TR-313", "2-4": "TR-313"]
        )
        store.add(
            Self.code("B11300001", [Self.fall, Self.spring], sharedAt: sharedAt), nickname: "小明",
            courses: ["1151": [course]], importedAt: importedAt, for: testSignIn
        )
        store.add(Self.code(nil, [Self.spring]), nickname: "Hua", courses: [:], importedAt: importedAt, for: testSignIn)

        let reloaded = Self.store(folder).people

        #expect(reloaded.map(\.id) == store.people.map(\.id))
        #expect(reloaded.map(\.nickname) == ["小明", "Hua"])
        #expect(reloaded.map(\.studentId) == ["B11300001", nil])
        #expect(reloaded.map(\.importedAt) == [importedAt, importedAt])
        #expect(reloaded.map(\.sharedAt) == [sharedAt, nil])
        let terms = try #require(reloaded.first?.terms)
        #expect(terms.map(\.semester) == ["1151", "1142"])
        #expect(terms.map(\.courseNos) == [["CS1010001", "MA1010001"], ["EE1010002"]])
        let detail = try #require(terms.first?.courses.first)
        #expect(detail.courseName == "資料結構")
        #expect(detail.schedule == [2: ["3", "4"]])
        #expect(detail.classroom(weekday: 2, period: "4") == "TR-313")
        #expect(terms.last?.courses.isEmpty == true)
    }

    private static func penPal(_ id: UUID = UUID(), _ studentId: String = "B11300009") -> ImportedPerson {
        ImportedPerson(
            id: id, studentId: studentId, nickname: "阿明", importedAt: Date(timeIntervalSince1970: 1_796_780_700),
            sharedAt: nil, terms: [],
            penPal: ImportedPerson.PenPal(
                name: "王小明", pairedAt: Date(timeIntervalSince1970: 1_796_700_000),
                allowsMe: PenPalAPI.Allows(latestClassTable: true, clubs: true, assignments: false),
                iAllow: PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false),
                paused: true, pausedBy: .them,
                applied: ImportedPerson.PenPal.Applied(classTable: "a1", clubs: "b1")
            )
        )
    }

    @Test("a file version 4.1.2 wrote loads as it was, and is written back without a pen pal's keys")
    func aFileFromBeforePenPals() throws {
        let folder = Folder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let id = UUID()
        try Data(#"""
        {"owner": "B11300000", "people": [{"id": "\#(id.uuidString)", "studentId": "B11300001", "nickname": "小明",
          "importedAt": 813593100.5, "sharedAt": 813564600, "placement": "longPressMenu",
          "terms": [{"semester": "1151", "courseNos": ["CS1010001", "MA1010001"], "courses": []}]}]}
        """#.utf8).write(to: folder.file)

        let store = Self.store(folder)

        let ming = try #require(store.people.first)
        #expect(store.people.count == 1)
        #expect((ming.id, ming.studentId, ming.nickname) == (id, "B11300001", "小明"))
        #expect(ming.importedAt == Date(timeIntervalSinceReferenceDate: 813_593_100.5))
        #expect(ming.sharedAt == Date(timeIntervalSinceReferenceDate: 813_564_600))
        #expect(ming.placement == .longPressMenu)
        #expect(ming.terms.map(\.courseNos) == [["CS1010001", "MA1010001"]])
        #expect(ming.penPal == nil)
        #expect(store.penPalsETag == nil)
        #expect(store.hasImportedClassTables)

        #expect(store.rename(id, to: "Ming", for: testSignIn) == .saved)
        let written = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.file)) as? [String: Any])
        let person = try #require((written["people"] as? [[String: Any]])?.first)
        #expect(Set(person.keys) == ["id", "studentId", "nickname", "importedAt", "sharedAt", "placement", "terms"])
        #expect(Set(written.keys) == ["owner", "people", "writtenBy"])
    }

    @Test("a pen pal is kept beside an imported class table, with its record and the list's ETag")
    func aPenPalIsKept() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        let pal = Self.penPal()

        #expect(store.update(for: testSignIn, penPalsETag: "\"v1\"") { $0.append(pal) } == .saved)
        #expect(store.rename(pal.id, to: "明", for: testSignIn) == .saved)

        let reloaded = Self.store(folder)
        #expect(reloaded.people.map(\.id) == [ming.id, pal.id])
        #expect(reloaded.people.first?.penPal == nil)
        #expect(reloaded.people.last?.nickname == "明")
        #expect(reloaded.people.last?.penPal == pal.penPal)
        #expect(reloaded.penPalsETag == "\"v1\"")
        #expect(reloaded.hasImportedClassTables)

        #expect(reloaded.update(for: testSignIn) { $0.removeAll { $0.id == ming.id } } == .saved)
        #expect(reloaded.hasImportedClassTables)
        #expect(Self.store(folder).penPalsETag == "\"v1\"")
        var warned = false, signedOut = false
        reloaded.requestSignOut(unsyncedData: false, confirm: { _ in warned = true }, signOut: { signedOut = true })
        #expect((warned, signedOut) == (false, true))
    }

    @Test("a share code of a paused pen pal updates their class table alone, which a sign-out then warns about, and a pen pal is not deleted as an imported one is")
    func aPenPalIsNotAnImport() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let pal = Self.penPal()
        store.update(for: testSignIn, penPalsETag: "\"v1\"") { $0.append(pal) }
        var warnings: [[String]] = []
        func requestSignOut() { store.requestSignOut(unsyncedData: false, confirm: { warnings.append($0) }, signOut: {}) }
        requestSignOut()
        #expect(warnings.isEmpty)

        let added = store.add(Self.code("B11300009", [Self.fall]), nickname: "Copy", courses: [:], for: testSignIn)

        #expect(added?.id == pal.id)
        #expect(store.people.map(\.id) == [pal.id])
        #expect(store.people.first?.terms.map(\.semester) == [Self.fall.semester])
        #expect(store.people.first?.nickname == "阿明")
        #expect(store.people.first?.penPal?.paused == true)
        requestSignOut()
        #expect(warnings == [[String(localized: "settings_sign_out_imported_tables")]])
        #expect(store.delete(pal.id, for: testSignIn) == .skipped)
        #expect(Self.store(folder).people.map(\.id) == [pal.id])
    }

    @Test("a pen pal's record lacking a later build's keys, or holding a value this build cannot read, still loads")
    func aPenPalsRecordFromAnotherBuild() throws {
        let folder = Folder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let allows = #"{"live_class_table": true, "clubs": false, "assignments": false}"#
        try Data(#"""
        {"owner": "B11300000", "penPalsETag": "\"v1\"", "people": [{"id": "\#(UUID().uuidString)", "studentId": "B11300009",
          "nickname": "阿明", "importedAt": 813593100, "terms": [],
          "penPal": {"pairedAt": 813593000, "allowsMe": \#(allows), "iAllow": \#(allows), "pausedBy": "someone new", "future": 1}}]}
        """#.utf8).write(to: folder.file)

        let store = Self.store(folder)

        let record = try #require(store.people.first?.penPal)
        #expect(record.pairedAt == Date(timeIntervalSinceReferenceDate: 813_593_000))
        #expect(!record.paused)
        #expect(record.pausedBy == nil)
        #expect(record.applied == ImportedPerson.PenPal.Applied())
    }

    @Test("pen pals another build wrote stay, and are read in full again", arguments: [nil, "4.2.9+146"])
    func penPalsAnotherBuildWrote(writtenBy: String?) throws {
        let folder = Folder()
        var pal = Self.penPal()
        pal.penPal?.applied = .init(classTable: "a1", clubs: "b1")
        Self.store(folder).update(for: testSignIn, penPalsETag: "\"v1\"") { $0.append(pal) }
        #expect(Self.store(folder).people.first?.penPal?.applied == pal.penPal?.applied)
        var file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.file)) as? [String: Any])
        file["writtenBy"] = writtenBy
        try JSONSerialization.data(withJSONObject: file).write(to: folder.file)

        let store = Self.store(folder)

        #expect(store.people.map(\.id) == [pal.id])
        #expect(store.people.first?.penPal?.applied == .init(classTable: ""))
        #expect(store.people.first?.penPal?.holdsReadClassTable == true)
        #expect(store.penPalsETag == nil)
        #expect(store.rename(pal.id, to: "明", for: testSignIn) == .saved)
        #expect(Self.store(folder).penPalsETag == nil)
        #expect(Self.store(folder).people.first?.penPal?.applied == .init(classTable: ""))
    }

    @Test("a pen pal the list no longer holds, removed while shown, gives way to the user's own class table")
    func aRemovedPenPalIsNotShown() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let pal = Self.penPal()
        store.update(for: testSignIn) { $0.append(pal) }
        store.show(pal.id)
        #expect(store.shownPerson?.id == pal.id)

        #expect(store.update(for: testSignIn, penPalsETag: .some(nil)) { $0.removeAll() } == .saved)

        #expect(store.shownPerson == nil)
        #expect(store.people.isEmpty)
        #expect(Self.store(folder).people.isEmpty)
    }

    @Test("an update for a sign-in that ended changes nothing, in memory or in the file")
    func anUpdateAfterSignOut() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let pal = Self.penPal()
        store.update(for: testSignIn, penPalsETag: "\"v1\"") { $0.append(pal) }

        #expect(store.update(for: endedTestSignIn, penPalsETag: "\"v2\"") { $0.removeAll() } == .failed)

        #expect(store.people.map(\.id) == [pal.id])
        #expect(store.penPalsETag == "\"v1\"")
        #expect(Self.store(folder).people.map(\.id) == [pal.id])
    }

    @Test("the file is left out of backups, after every write")
    func excludedFromBackup() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        #expect(try folder.file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        store.rename(ming.id, to: "Xiao Ming", for: testSignIn)

        #expect(try folder.file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test("a file that is there but cannot be read or decoded is not written over", arguments: [true, false])
    func unusableFileKept(unreadable: Bool) throws {
        let folder = Folder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let kept = Data((unreadable ? "{\"people\":[]}" : "{\"people\":\"written by a newer version\"}").utf8)
        try kept.write(to: folder.file)
        let path = folder.file.path
        if unreadable { try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path) }
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }

        let store = Self.store(folder)
        let imported = store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)

        #expect(imported == nil)
        #expect(store.people.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        #expect(try Data(contentsOf: folder.file) == kept)
    }

    @Test("a failed first write returns no person and publishes no in-memory import")
    func failedFirstWrite() throws {
        let folder = Folder()
        let store = Self.store(folder)
        try Data("blocked parent".utf8).write(to: folder.url)

        #expect(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn) == nil)
        #expect(store.people.isEmpty)
        #expect(store.shownPersonID == nil)
    }

    @Test("failed changes preserve the previous person, selection and durable file", arguments: ["update", "rename", "delete", "move"])
    func failedChangesKeepPreviousState(action: String) throws {
        let folder = Folder()
        let store = Self.store(folder)
        let person = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        store.show(person.id)
        let kept = try Data(contentsOf: folder.file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }

        switch action {
        case "update":
            #expect(store.add(Self.code("B11300001", [Self.spring]), nickname: "Hua", courses: [:], for: testSignIn) == nil)
        case "rename":
            store.rename(person.id, to: "New name", for: testSignIn)
        case "move":
            store.move(person.id, to: .other, before: nil, for: testSignIn)
        default:
            store.delete(person.id, for: testSignIn)
        }

        #expect(store.people.map(\.id) == [person.id])
        #expect(store.people.first?.nickname == "Ming")
        #expect(store.people.first?.placement == .rotation)
        #expect(store.people.first?.terms.map(\.semester) == ["1151"])
        #expect(store.shownPersonID == person.id)
        #expect(try Data(contentsOf: folder.file) == kept)
    }

    @Test("signing out empties the store and its file")
    func signOutEmpties() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        store.show(ming.id)

        store.removeAll()

        #expect(store.people.isEmpty)
        #expect(!store.hasImportedClassTables)
        #expect(store.shownPersonID == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.file.path))
        #expect(Self.store(folder).people.isEmpty)
    }

    @Test("another student ID signing in empties the store, and the same one signing in again keeps it")
    func signInRules() {
        let folder = Folder()
        let store = Self.store(folder)
        store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)

        store.accountDidSignIn(studentId: "B11300000", for: testSignIn)
        #expect(store.people.count == 1)
        #expect(Self.store(folder).people.count == 1)

        store.accountDidSignIn(studentId: "B11399999", for: testSignIn)
        #expect(store.people.isEmpty)
        #expect(Self.store(folder).people.isEmpty)
    }

    @Test("a store owned by one account is read as that account's after a relaunch")
    func ownerOutlivesRelaunch() {
        let folder = Folder()
        Self.store(folder).add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)

        let relaunched = Self.store(folder)
        relaunched.accountDidSignIn(studentId: "B11399999", for: testSignIn)

        #expect(relaunched.people.isEmpty)
    }

    @Test("people imported while signed out stay with the first account that signs in")
    func importedWhileSignedOut() {
        let folder = Folder()
        let account = Account()
        account.studentId = nil
        let store = Self.store(folder, account)
        store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)

        store.accountDidSignIn(studentId: "B11300000", for: testSignIn)
        #expect(store.people.count == 1)

        store.accountDidSignIn(studentId: "B11399999", for: testSignIn)
        #expect(store.people.isEmpty)
    }

    @Test("once its last person is deleted, the store belongs to whoever imports next")
    func emptiedStoreChangesHands() throws {
        let folder = Folder()
        let account = Account()
        let store = Self.store(folder, account)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        store.delete(ming.id, for: testSignIn)

        account.studentId = "B11399999"
        store.accountDidSignIn(studentId: "B11399999", for: testSignIn)
        store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn)
        Self.store(folder, account).accountDidSignIn(studentId: "B11399999", for: testSignIn)

        #expect(Self.store(folder, account).people.map(\.nickname) == ["Hua"])
    }

    @Test("an import under another account than the store's drops the earlier account's people")
    func importUnderAnotherAccount() {
        let folder = Folder()
        let account = Account()
        let store = Self.store(folder, account)
        store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn)

        account.studentId = "B11399999"
        store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn)

        #expect(store.people.map(\.nickname) == ["Hua"])
    }

    private static func placed(_ store: ImportedClassTableStore) -> [ImportedPerson.Placement: [String]] {
        Dictionary(grouping: store.people, by: \.placement).mapValues { $0.map(\.nickname) }
    }

    private static func four(in store: ImportedClassTableStore) throws -> [ImportedPerson] {
        try ["A", "B", "C", "D"].enumerated().map { index, name in
            try #require(store.add(Self.code("B1130000\(index + 1)", [Self.fall]), nickname: name, courses: [:], for: testSignIn))
        }
    }

    @Test("a file from before placements, or with a placement this build does not know, puts everyone in the rotation")
    func filesWithoutAPlacementReadAsTheRotation() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let people = try Self.four(in: store)
        store.move(people[1].id, to: .other, before: nil, for: testSignIn)
        store.move(people[2].id, to: .longPressMenu, before: nil, for: testSignIn)
        var file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: folder.file)) as? [String: Any])
        var stored = try #require(file["people"] as? [[String: Any]])
        #expect(stored.compactMap { $0["placement"] as? String } == ["rotation", "rotation", "other", "longPressMenu"])
        stored[0]["placement"] = nil
        stored[1]["placement"] = nil
        stored[2]["placement"] = "pinned"
        file["people"] = stored
        try JSONSerialization.data(withJSONObject: file).write(to: folder.file)

        let reloaded = Self.store(folder)

        #expect(reloaded.people.map(\.nickname) == ["A", "D", "B", "C"])
        #expect(Self.placed(reloaded) == [.rotation: ["A", "D", "B"], .longPressMenu: ["C"]])
    }

    @Test("someone new joins the rotation, and a new import of them or a rename keeps their placement")
    func newPeopleJoinTheRotation() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let ming = try #require(store.add(Self.code("B11300001", [Self.fall]), nickname: "Ming", courses: [:], for: testSignIn))
        #expect(ming.placement == .rotation)

        store.move(ming.id, to: .other, before: nil, for: testSignIn)
        store.add(Self.code("B11300001", [Self.spring]), nickname: "Ming", courses: [:], for: testSignIn)
        store.rename(ming.id, to: "Xiao Ming", for: testSignIn)
        store.updateCourses(
            ming.id, semester: "1142", courseNos: Self.spring.courseNos, courses: [],
            importedAt: try #require(store.people.first).importedAt, for: testSignIn
        )
        store.add(Self.code("B11300002", [Self.fall]), nickname: "Hua", courses: [:], for: testSignIn)

        #expect(Self.placed(store) == [.other: ["Xiao Ming"], .rotation: ["Hua"]])
        #expect(Self.placed(Self.store(folder)) == [.other: ["Xiao Ming"], .rotation: ["Hua"]])
    }

    @Test("a move reorders within a placement, moves between placements and into an empty one, and is kept")
    func movesWithinAndAcrossPlacements() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let people = try Self.four(in: store)
        let (a, b, c, d) = (people[0].id, people[1].id, people[2].id, people[3].id)

        #expect(store.move(a, to: .rotation, before: c, for: testSignIn) == .saved)
        #expect(Self.placed(store) == [.rotation: ["B", "A", "C", "D"]])
        store.move(d, to: .rotation, before: b, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D", "B", "A", "C"]])
        store.move(b, to: .rotation, before: nil, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D", "A", "C", "B"]])

        store.move(c, to: .other, before: nil, for: testSignIn)
        store.move(a, to: .other, before: c, for: testSignIn)
        store.move(b, to: .longPressMenu, before: nil, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D"], .other: ["A", "C"], .longPressMenu: ["B"]])
        store.move(a, to: .other, before: nil, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D"], .other: ["C", "A"], .longPressMenu: ["B"]])
        store.move(c, to: .longPressMenu, before: d, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D"], .other: ["A"], .longPressMenu: ["B", "C"]])
        store.move(c, to: .other, before: a, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D"], .other: ["C", "A"], .longPressMenu: ["B"]])
        #expect(store.move(UUID(), to: .rotation, before: nil, for: testSignIn) == .skipped)
        #expect(store.move(a, to: .rotation, before: a, for: testSignIn) == .skipped)

        store.delete(c, for: testSignIn)
        #expect(Self.placed(store) == [.rotation: ["D"], .other: ["A"], .longPressMenu: ["B"]])
        #expect(Self.placed(Self.store(folder)) == Self.placed(store))
        #expect(Self.store(folder).people.map(\.nickname) == store.people.map(\.nickname))
    }

    @Test("a move after the sign-in ended writes nothing")
    func moveAfterSignOut() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let people = try Self.four(in: store)
        let kept = try Data(contentsOf: folder.file)

        #expect(store.move(people[0].id, to: .other, before: nil, for: endedTestSignIn) == .failed)

        #expect(Self.placed(store) == [.rotation: ["A", "B", "C", "D"]])
        #expect(try Data(contentsOf: folder.file) == kept)
    }

    @Test("the next class table steps through the user and the rotation only")
    func showNextKeepsToTheRotation() throws {
        let folder = Folder()
        let store = Self.store(folder)
        let people = try Self.four(in: store)
        store.move(people[1].id, to: .longPressMenu, before: nil, for: testSignIn)
        store.move(people[2].id, to: .other, before: nil, for: testSignIn)

        var shown: [String] = []
        for _ in 0..<3 {
            store.showNext()
            shown.append(store.shownPerson?.nickname ?? "user")
        }
        #expect(shown == ["A", "D", "user"])

        store.show(people[2].id)
        store.showNext()
        #expect(store.shownPerson?.nickname == "A")
    }
}
