import Defaults
import Foundation
import Testing
@testable import TigerDuck

@Suite(.serialized)
@MainActor
struct ClassTableSwitchingTests {
    private typealias Term = ClassTableShareCode.Term

    private static let catalogueKey = "semesterCatalog.semesters"

    private final class Folder {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClassTableSwitchingTests-\(UUID().uuidString)", isDirectory: true)
        var file: URL { url.appendingPathComponent("imported_class_tables.json") }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private struct People {
        let store: ImportedClassTableStore
        let ming: ImportedPerson
        let hua: ImportedPerson
    }

    private static func course(_ courseNo: String, _ name: String, semester: String, classroom: String = "") -> SDCourse {
        SDCourse(
            courseNo: courseNo, courseName: name, credits: 3, classroom: classroom,
            schedule: [1: ["3", "4"]], semester: semester
        )
    }

    private static func people(_ folder: Folder) throws -> People {
        let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
        let ming = try #require(store.add(
            ClassTableShareCode(format: .tigerDuck, studentId: "B11300001", sharedAt: nil, terms: [
                Term(semester: "1151", courseNos: ["CS1010001"]),
                Term(semester: "1142", courseNos: ["EE1010002"]),
            ]),
            nickname: "Ming",
            courses: [
                "1151": [course("CS1010001", "Data Structures", semester: "1151")],
                "1142": [course("EE1010002", "Circuits", semester: "1142")],
            ], for: testSignIn
        ))
        let hua = try #require(store.add(
            ClassTableShareCode(format: .tigerDuck, studentId: "B11300002", sharedAt: nil, terms: [
                Term(semester: "1141", courseNos: ["MA1010001"]),
                Term(semester: "1142", courseNos: ["PE1010002"]),
            ]),
            nickname: "Hua",
            courses: [
                "1141": [course("MA1010001", "Calculus", semester: "1141")],
                "1142": [course("PE1010002", "Swimming", semester: "1142")],
            ], for: testSignIn
        ))
        return People(store: store, ming: ming, hua: hua)
    }

    private static func withCatalogue(_ terms: [String], storedPick: String?, _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let savedTerms = defaults.stringArray(forKey: catalogueKey)
        let savedPick = Defaults[.classTableSelectedSemester]
        defer {
            defaults.set(savedTerms, forKey: catalogueKey)
            Defaults[.classTableSelectedSemester, for: testSignIn] = savedPick
        }
        defaults.set(terms, forKey: catalogueKey)
        Defaults[.classTableSelectedSemester, for: testSignIn] = storedPick
        try SchoolTerms.withTerms(byDate: "1151", operation: body)
    }

    private static func withCatalogue(_ terms: [String], storedPick: String?, _ body: () async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard
        let savedTerms = defaults.stringArray(forKey: catalogueKey)
        let savedPick = Defaults[.classTableSelectedSemester]
        defer {
            defaults.set(savedTerms, forKey: catalogueKey)
            Defaults[.classTableSelectedSemester, for: testSignIn] = savedPick
        }
        defaults.set(terms, forKey: catalogueKey)
        Defaults[.classTableSelectedSemester, for: testSignIn] = storedPick
        try await SchoolTerms.$byDateForTesting.withValue("1151") {
            try await AcademicCalendar.$cachedForTesting.withValue(.inSession("1151"), operation: body)
        }
    }

    private static func show(_ id: UUID?, in people: People, on viewModel: ClassTableViewModel) {
        people.store.show(id)
        viewModel.showShownTable()
    }

    @Test("the page that sizes course names draws the student's own class table while the class table page shows someone else's")
    func theSizePageShowsOnesOwn() throws {
        try Self.withCatalogue(["1151", "1142"], storedPick: nil) {
            let people = try Self.people(Folder())
            people.store.show(people.ming.id)
            let viewModel = ClassTableViewModel(courses: CourseStore(folders: CacheFolders(root: Folder().url)), importedTables: people.store)
            viewModel.courseStore.apply(.addByHand(Self.course("PH1010001", "Physics", semester: "1151"), semester: "1151"), for: testSignIn)

            FontSizeSettingsView.showOwnTable(in: viewModel)

            #expect(viewModel.courses.map(\.courseNo) == ["PH1010001"])
            #expect(people.store.shownPerson?.id == people.ming.id)
        }
    }

    @Test("a shown pen pal's class table marks and lists their assignments that are not done while they allow them, opens one by its description, and has their clubs in their colours")
    func aPenPalsAssignmentsAndClubs() throws {
        try Self.withCatalogue(["1152", "1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let allows = PenPalAPI.Allows(latestClassTable: true, clubs: true, assignments: true)
            var record = ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
            record.listed = PenPalAPI.Versions(classTable: "a", clubs: "c", assignments: "s")
            record.clubs = [.init(id: 93, color: "#D35400"), .init(id: 41, color: nil)]
            let penPal = ImportedPerson(
                id: UUID(), studentId: "B11300009", nickname: "Pal", importedAt: Date(), sharedAt: nil,
                terms: [.init(semester: "1151", courseNos: ["CS1010001"], courses: [Self.course("CS1010001", "Data Structures", semester: "1151")])],
                penPal: record
            )
            people.store.update(for: testSignIn) { $0.append(penPal) }
            let soon = Date(timeIntervalSince1970: 1_797_000_000)
            func assignment(_ id: Int, _ title: String, courseNo: String = "CS1010001", semester: String = "1151", due: Date?, done: Bool = false) -> PenPalRefresh.Assignments.Element {
                .init(id: id, semester: semester, courseNo: courseNo, title: title, dueAt: due, cutoffAt: nil, description: "\(title)\nmore", done: done)
            }
            PenPalRefresh.shared.show([
                assignment(1, "Later", due: soon.addingTimeInterval(86_400)), assignment(2, "Sooner &amp; first", due: soon),
                assignment(3, "No due", due: nil), assignment(4, "Done", due: soon, done: true),
                assignment(5, "Another course", courseNo: "MA1010001", due: soon), assignment(6, "Another term", semester: "1142", due: soon),
            ], of: penPal.id)
            defer { PenPalRefresh.shared.show([], of: penPal.id) }
            let viewModel = ClassTableViewModel(importedTables: people.store)

            #expect(!viewModel.hasAssignment(for: "CS1010001"))
            Self.show(penPal.id, in: people, on: viewModel)
            #expect(viewModel.hasAssignment(for: "CS1010001"))
            #expect(viewModel.hasAssignment(for: "MA1010001"))
            #expect(!viewModel.hasAssignment(for: "EE1010002"))
            let listed = viewModel.assignmentsFor(courseNo: "CS1010001", in: "1151")
            #expect(listed.map(\.displayTitle) == ["Sooner & first", "Later", "No due"])
            #expect(listed.map(\.dueDate) == [soon, soon.addingTimeInterval(86_400), nil])
            let first = try #require(listed.first)
            let opened = try #require(viewModel.people.sharedAssignment(first))
            #expect(opened == SharedAssignment(id: "pen-pal-2", courseNo: "CS1010001", semester: "1151", title: "Sooner & first", due: soon, description: "Sooner &amp; first\nmore"))
            #expect(viewModel.people.current(opened) == opened)
            #expect(viewModel.people.sharedAssignment(SDAssignment(assignmentId: "2", courseNo: "CS1010001", courseName: "", title: "Own", dueDate: nil)) == nil)

            #expect(penPal.sharedClubs(in: "1151").map(\.id) == [93, 41])
            #expect(penPal.sharedClubs(in: "1151").map(\.color) == [
                0xD35400, ClubSubscriptions.defaultColor(of: 41, palette: TigerDuckTheme.coursePaletteHexes),
            ])
            #expect(penPal.sharedClubs(in: "1142").isEmpty)
            #expect(penPal.sharedClubs(in: "1152").isEmpty)
            #expect(people.ming.sharedClubs(in: "1151").isEmpty)

            people.store.update(for: testSignIn) { people in
                people[people.count - 1].penPal?.allowsMe.assignments = false
            }
            #expect(!viewModel.hasAssignment(for: "CS1010001"))
            #expect(viewModel.assignmentsFor(courseNo: "CS1010001", in: "1151").isEmpty)
            #expect(viewModel.people.current(opened) == nil)
        }
    }

    @Test("the page keeps the class table on screen until it follows the store, and then closes a course sheet of the one it showed")
    func aSwitchWaitsForThePage() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)

            people.store.show(people.ming.id)
            #expect(viewModel.shownPerson == nil)
            viewModel.showShownTable()
            #expect(viewModel.shownPerson?.id == people.ming.id)

            viewModel.selection.select(today: try #require(viewModel.courses.first), now: Date())
            viewModel.showShownTable()
            #expect(viewModel.selection.course != nil)
            people.store.show(nil)
            #expect(viewModel.shownPerson?.id == people.ming.id)
            viewModel.showShownTable()
            #expect(viewModel.shownPerson == nil)
            #expect(viewModel.selection.course == nil)
        }
    }

    @Test("a pick of the current term is dropped while someone else's class table is shown")
    func pickDroppedUnderAShownTable() throws {
        try Self.withCatalogue(["1152", "1151", "1142"], storedPick: "1152") {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.ming.id, in: people, on: viewModel)

            SchoolTerms.$byDateForTesting.withValue("1152") {
                viewModel.reloadFromCache()
            }

            #expect(viewModel.shownPerson?.id == people.ming.id)
            #expect(Defaults[.classTableSelectedSemester] == nil)
        }
    }

    @Test("a relaunch opens on the user's own class table")
    func relaunchOpensOnTheUser() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let folder = Folder()
            let people = try Self.people(folder)
            people.store.show(people.ming.id)

            let relaunched = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
            let viewModel = ClassTableViewModel(importedTables: relaunched)
            viewModel.reloadFromCache()

            #expect(relaunched.people.count == 2)
            #expect(viewModel.shownPerson == nil)
            #expect(viewModel.currentSemester == "1151")
            #expect(viewModel.availableSemesters == ["1151", "1142", "1141"])
            #expect(!viewModel.courses.contains { $0.courseNo == "CS1010001" })
        }
    }

    @Test("someone else's class table keeps the term on screen when they shared it")
    func switchKeepsTheTerm() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)

            Self.show(people.ming.id, in: people, on: viewModel)

            #expect(viewModel.shownPerson?.id == people.ming.id)
            #expect(viewModel.currentSemester == "1151")
            #expect(viewModel.availableSemesters == ["1151", "1142"])
            #expect(viewModel.courses.map(\.courseNo) == ["CS1010001"])
            #expect(viewModel.grid.totalCredits == 3)
        }
    }

    @Test("someone else's class table without the current term opens on the nearest of theirs, which is no pick")
    func switchOpensTheirNearestTerm() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)

            Self.show(people.hua.id, in: people, on: viewModel)

            #expect(viewModel.currentSemester == "1142")
            #expect(viewModel.availableSemesters == ["1142", "1141"])
            #expect(viewModel.courses.map(\.courseNo) == ["PE1010002"])
            #expect(Defaults[.classTableSelectedSemester] == nil)
        }
    }

    @Test("a term picked on any class table stays through every switch, and a table without it opens on its nearest term")
    func aPickHoldsForEveryTable() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: "1142") {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.hua.id, in: people, on: viewModel)

            viewModel.pickSemester("1141", for: AccountSession.school.currentSignIn)

            #expect(viewModel.courses.map(\.courseNo) == ["MA1010001"])
            #expect(Defaults[.classTableSelectedSemester] == "1141")

            Self.show(people.ming.id, in: people, on: viewModel)
            #expect(viewModel.currentSemester == "1142")
            #expect(Defaults[.classTableSelectedSemester] == "1141")

            Self.show(nil, in: people, on: viewModel)
            #expect(viewModel.shownPerson == nil)
            #expect(viewModel.currentSemester == "1141")
            #expect(viewModel.availableSemesters == ["1151", "1142", "1141"])
        }
    }

    @Test("the user's own class table opens on its nearest term to one picked on someone else's that it does not offer")
    func ownTableWithoutThePickedTerm() throws {
        try Self.withCatalogue(["1151", "1142"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.hua.id, in: people, on: viewModel)
            viewModel.pickSemester("1141", for: AccountSession.school.currentSignIn)

            Self.show(nil, in: people, on: viewModel)

            #expect(viewModel.currentSemester == "1142")
            #expect(viewModel.availableSemesters == ["1151", "1142"])
            #expect(Defaults[.classTableSelectedSemester] == "1141")
            #expect(ClassTableViewModel(importedTables: people.store).currentSemester == "1142")

            UserDefaults.standard.set(["1151", "1142", "1141"], forKey: Self.catalogueKey)
            viewModel.reloadFromCache()
            #expect(viewModel.currentSemester == "1141")
        }
    }

    @Test("the user's own class table opens on its own term again, the newest when none was picked")
    func backToTheUsersOwnTerm() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.hua.id, in: people, on: viewModel)
            #expect(viewModel.currentSemester == "1142")

            Self.show(nil, in: people, on: viewModel)

            #expect(viewModel.currentSemester == "1151")
            #expect(Defaults[.classTableSelectedSemester] == nil)
        }
    }

    @Test("deleting the shown person shows the user's own class table again")
    func deletingTheShownPersonReturnsToTheUser() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.ming.id, in: people, on: viewModel)

            viewModel.people.startDeletingPerson()
            #expect(viewModel.people.isDeletingPerson)
            #expect(viewModel.people.personInAlert?.nickname == "Ming")
            viewModel.people.deletePersonInAlert()
            #expect(viewModel.shownPerson?.nickname == "Ming")
            viewModel.showShownTable()

            #expect(people.store.people.map(\.nickname) == ["Hua"])
            #expect(viewModel.shownPerson == nil)
            #expect(viewModel.availableSemesters == ["1151", "1142", "1141"])
            #expect(!viewModel.courses.contains { $0.courseNo == "CS1010001" })
            #expect(viewModel.people.personInAlert?.nickname == "Ming")
        }
    }

    @Test("an open rename or delete acts on the person it names, though another window switched since")
    func alertsActOnThePersonTheyName() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.ming.id, in: people, on: viewModel)

            viewModel.people.startRenamingPerson()
            Self.show(people.hua.id, in: people, on: viewModel)
            viewModel.people.nicknameDraft = "Xiao Ming"
            viewModel.people.saveNickname()
            #expect(people.store.people.map(\.nickname) == ["Xiao Ming", "Hua"])

            Self.show(people.ming.id, in: people, on: viewModel)
            viewModel.people.startDeletingPerson()
            Self.show(people.hua.id, in: people, on: viewModel)
            viewModel.people.deletePersonInAlert()
            #expect(people.store.people.map(\.nickname) == ["Hua"])
        }
    }

    @Test("someone else's class table edits nothing and shows none of the user's assignments")
    func anotherTableIsReadOnly() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.ming.id, in: people, on: viewModel)
            let assignment = SDAssignment(
                assignmentId: "1", courseNo: "CS1010001", courseName: "Data Structures",
                title: "Homework 1", dueDate: .distantFuture
            )
            viewModel.assignments = [assignment]
            let theirs = try #require(viewModel.courses.first)

            #expect(!viewModel.hasAssignment(for: "CS1010001"))
            #expect(viewModel.assignmentsFor(courseNo: "CS1010001", in: "1151").isEmpty)
            #expect(!viewModel.editor.offersIgnoreAssignments)
            #expect(!viewModel.editor.ignoresAssignments(of: "CS1010001"))
            #expect(viewModel.todayCourses.isEmpty)

            viewModel.editor.startRename(theirs)
            viewModel.editor.startRecolor(theirs)
            #expect(!viewModel.editor.dialogs.showRenameAlert)
            #expect(viewModel.editor.dialogs.courseToRename == nil)
            #expect(viewModel.editor.dialogs.courseToRecolor == nil)
            #expect(!viewModel.editor.addCourse(Self.course("GE1010001", "Art", semester: "1151")))
            viewModel.editor.deleteCourse(theirs, shownIn: viewModel.currentSemester)
            #expect(viewModel.courses.map(\.courseNo) == ["CS1010001"])

            Self.show(nil, in: people, on: viewModel)
            viewModel.assignments = [assignment]
            #expect(viewModel.hasAssignment(for: "CS1010001"))
        }
    }

    @Test("a switch to someone else's class table closes the user's own edits, which then save nothing")
    func switchClosesTheUsersEdits() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            let own = Self.course("GE1010009", "Own course", semester: "1151")
            viewModel.editor.dialogs.courseToRename = own
            viewModel.editor.dialogs.renameText = "Renamed"
            viewModel.editor.dialogs.showRenameAlert = true
            viewModel.editor.dialogs.courseToRecolor = own
            viewModel.editor.dialogs.showAddCourse = true
            let customNames = CourseStore.shared.loadCourseCustomNames()
            let userAdded = CourseStore.shared.loadUserAddedCourses().map(\.courseNo)

            Self.show(people.ming.id, in: people, on: viewModel)
            #expect(!viewModel.editor.dialogs.showRenameAlert)
            #expect(viewModel.editor.dialogs.courseToRecolor == nil)
            #expect(!viewModel.editor.dialogs.showAddCourse)

            viewModel.editor.dialogs.courseToRename = own
            viewModel.editor.confirmRename()
            viewModel.editor.revertRename(own)
            viewModel.editor.removeUserAddedCourse(courseNo: "CS1010001")
            #expect(CourseStore.shared.loadCourseCustomNames() == customNames)
            #expect(CourseStore.shared.loadUserAddedCourses().map(\.courseNo) == userAdded)
        }
    }

    @Test("a sign-out in another window closes the user's own edits, which then save nothing")
    func signOutClosesTheUsersEdits() throws {
        let viewModel = ClassTableViewModel(importedTables: try Self.people(Folder()).store)
        let own = Self.course("GE1010009", "Own course", semester: "1151")
        own.customName = "Own name"
        viewModel.editor.dialogs.courseToRename = own
        viewModel.editor.dialogs.renameText = "Renamed"
        viewModel.editor.dialogs.showRenameAlert = true
        viewModel.editor.dialogs.courseToRecolor = own
        viewModel.editor.dialogs.showAddCourse = true
        viewModel.editor.dialogs.showResetConfirm = true
        let customNames = CourseStore.shared.loadCourseCustomNames()

        viewModel.editor.closeDialogs()
        #expect(!viewModel.editor.dialogs.showRenameAlert)
        #expect(viewModel.editor.dialogs.courseToRecolor == nil)
        #expect(!viewModel.editor.dialogs.showAddCourse)
        #expect(!viewModel.editor.dialogs.showResetConfirm)

        viewModel.editor.confirmRename()
        viewModel.editor.revertRename(own)
        #expect(own.customName == "Own name")
        #expect(CourseStore.shared.loadCourseCustomNames() == customNames)
    }

    @Test("the user's deleted courses and custom names stay off someone else's same course numbers")
    func usersEditsStayOffTheirCourses() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            viewModel.editor.deletedCourseNos = [CourseTombstone.key(semester: "1151", courseNo: "CS1010001")]
            viewModel.editor.courseCustomNames = ["CS1010001": [viewModel.editor.currentLocale: "Own name"]]

            Self.show(people.ming.id, in: people, on: viewModel)

            #expect(viewModel.courses.map(\.courseNo) == ["CS1010001"])
            #expect(viewModel.courses.first?.customName == nil)
        }
    }

    enum LateChange: CaseIterable {
        case none, signOut, switchToSomeoneElse, otherTerm
    }

    @Test("a pull of the user's own term writes back only to the same sign-in and the same term on screen", arguments: LateChange.allCases)
    func lateOwnRefresh(change: LateChange) throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: "1142") {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(nil, in: people, on: viewModel)
            #expect(viewModel.currentSemester == "1142")
            let fetched = [Self.course("GE1010009", "Fetched course", semester: "1142")]
            var signedOut = false
            switch change {
            case .none: break
            case .signOut: signedOut = true
            case .switchToSomeoneElse: Self.show(people.hua.id, in: people, on: viewModel)
            case .otherTerm: viewModel.pickSemester("1141", for: AccountSession.school.currentSignIn)
            }
            let onScreen = viewModel.courses.map(\.courseNo)
            let saved = CourseStore.shared.loadCourses(semester: "1142")
            defer { CourseStore.shared.saveCourses(saved, semester: "1142", for: testSignIn) }
            if !signedOut { CourseStore.shared.saveCourses(fetched, semester: "1142", for: testSignIn) }

            viewModel.loader.reloadFromStoresAfterFetch(signedOutSince: signedOut)

            #expect(viewModel.courses.map(\.courseNo) == (change == .none ? ["GE1010009"] : onScreen))
        }
    }

    @Test("someone else's course numbers get no saved colour of the user's")
    func noSavedColoursForTheirCourses() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let folder = Folder()
            let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
            let theirs = "QQ" + UUID().uuidString.prefix(7)
            #expect(TigerDuckTheme.courseColorMap[theirs] == nil)
            let person = try #require(store.add(
                ClassTableShareCode(format: .tigerDuck, studentId: "B11300003", sharedAt: nil, terms: [
                    Term(semester: "1151", courseNos: [theirs]),
                ]),
                nickname: "Chen",
                courses: ["1151": [Self.course(theirs, "Rare course", semester: "1151")]], for: testSignIn
            ))
            let viewModel = ClassTableViewModel(importedTables: store)

            store.show(person.id)
            viewModel.showShownTable()

            #expect(viewModel.courses.map(\.courseNo) == [theirs])
            #expect(TigerDuckTheme.courseColorMap[theirs] == nil)
        }
    }

    @Test("a reload on someone else's class table gives the user's last term list no colours")
    func reloadOnTheirTableAfterASignOut() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let folder = Folder()
            let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
            let person = try #require(store.add(
                ClassTableShareCode(format: .tigerDuck, studentId: "B11300003", sharedAt: nil, terms: [
                    Term(semester: "1151", courseNos: ["QQ0000001"]),
                ]),
                nickname: "Chen",
                courses: ["1151": [Self.course("QQ0000001", "Their course", semester: "1151")]], for: testSignIn
            ))
            let viewModel = ClassTableViewModel(importedTables: store)
            store.show(person.id)
            viewModel.showShownTable()
            let departing = "QQ" + UUID().uuidString.prefix(7)
            viewModel.today.courses = [Self.course(departing, "Departing course", semester: "1151")]

            viewModel.reloadFromCache()

            #expect(TigerDuckTheme.courseColorMap[departing] == nil)
        }
    }

    @Test("Save takes an empty nickname only for someone with a student ID to show instead, and a saved one replaces the person's")
    func renameNeedsANickname() throws {
        try Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store)
            Self.show(people.ming.id, in: people, on: viewModel)

            viewModel.people.startRenamingPerson()
            #expect(viewModel.people.isRenamingPerson)
            #expect(viewModel.people.nicknameDraft == "Ming")
            #expect(viewModel.people.canSaveNickname)

            viewModel.people.nicknameDraft = " \n "
            #expect(viewModel.people.canSaveNickname == (people.ming.studentId?.isEmpty == false))

            viewModel.people.nicknameDraft = " Xiao Ming "
            #expect(viewModel.people.canSaveNickname)
            viewModel.people.saveNickname()

            #expect(viewModel.shownPerson?.nickname == "Xiao Ming")
            #expect(people.store.people.map(\.nickname) == ["Xiao Ming", "Hua"])
        }
    }

    @Test("a pull on someone else's class table looks their term up again, and only that term")
    func pullLooksTheTermUpAgain() async throws {
        try await Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {

            let people = try Self.people(Folder())
            var lookups: [(semester: String, courseNos: [String], current: [String])] = []
            var answers: [[SDCourse]?] = [
                [Self.course("CS1010001", "Data Structures", semester: "1151", classroom: "TR-313")],
                nil,
            ]
            let viewModel = ClassTableViewModel(importedTables: people.store) { semester, courseNos, current in
                lookups.append((semester, courseNos, current.map(\.courseNo)))
                return answers.removeFirst()
            }

            await viewModel.refreshShownPerson(for: testSignIn)
            #expect(lookups.isEmpty, "the user's own class table refreshes from the school as before")

            Self.show(people.ming.id, in: people, on: viewModel)
            await viewModel.refreshShownPerson(for: testSignIn)

            #expect(lookups.map(\.semester) == ["1151"])
            #expect(lookups.first?.courseNos == ["CS1010001"])
            #expect(lookups.first?.current == ["CS1010001"])
            #expect(viewModel.courses.map(\.classroom) == ["TR-313"])
            #expect(!viewModel.people.failures.showsLookupFailed)
            #expect(!viewModel.people.isRefreshing)
            var stored = try #require(people.store.people.first)
            #expect(stored.courses(in: "1151").map(\.classroom) == ["TR-313"])
            #expect(stored.courses(in: "1142").map(\.courseName) == ["Circuits"])

            await viewModel.refreshShownPerson(for: testSignIn)

            #expect(lookups.count == 2)
            #expect(viewModel.people.failures.showsLookupFailed)
            stored = try #require(people.store.people.first)
            #expect(stored.courses(in: "1151").map(\.classroom) == ["TR-313"])
            #expect(viewModel.courses.map(\.classroom) == ["TR-313"])
        }
    }

    @Test("a pull-to-refresh whose action was cancelled still reads the pen pals and looks the shown person up")
    func cancelledPullStillRefreshes() async throws {
        try await Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store) { _, _, _ in
                Task.isCancelled ? nil : [Self.course("CS1010001", "Data Structures", semester: "1151", classroom: "TR-313")]
            }
            Self.show(people.ming.id, in: people, on: viewModel)
            var readWhileCancelled: Bool?

            let pull = Task { await viewModel.refreshShownPerson(for: testSignIn) { readWhileCancelled = Task.isCancelled } }
            pull.cancel()
            await pull.value

            #expect(readWhileCancelled == false)
            #expect(!viewModel.people.failures.showsLookupFailed)
            #expect(viewModel.courses.map(\.classroom) == ["TR-313"])
        }
    }

    @Test("a pull looks up whom it was pulled on, for the sign-in it began with", arguments: [true, false])
    func aPullKeepsItsTarget(signsOut: Bool) async throws {
        let people = try Self.people(Folder())
        people.store.show(people.ming.id)
        var lookups: [[String]] = []
        let model = ShownPersonModel(store: people.store) { _, courseNos, current in
            lookups.append(courseNos)
            return current
        }
        let gate = TestGate()
        let account = TestSignIn()
        let pull = Task { await model.refresh(semester: "1142", for: account.signIn) { await gate.wait() } }
        try await waitUntil { gate.isWaiting }

        people.store.show(people.hua.id)
        model.showStoredPerson()
        if signsOut { account.signOut() }
        gate.open()

        #expect(await pull.value == .nothingToShow)
        #expect(lookups == (signsOut ? [] : [["EE1010002"]]))
    }

    @Test("a pull goes on for an imported class table that became a pen pal's while it read")
    func aPullFollowsAnImportThatBecameAPenPal() async throws {
        let people = try Self.people(Folder())
        people.store.show(people.ming.id)
        var lookups = 0
        let model = ShownPersonModel(store: people.store) { _, _, current in
            lookups += 1
            return current
        }
        let pairing = UUID()

        let refreshed = await model.refresh(semester: "1142", for: testSignIn) {
            people.store.update(for: testSignIn) { stored in
                stored = stored.map { person in
                    guard person.id == people.ming.id else { return person }
                    return ImportedPerson(
                        id: pairing, studentId: person.studentId, nickname: person.nickname, importedAt: person.importedAt,
                        sharedAt: nil, terms: person.terms, importID: person.id
                    )
                }
            }
            people.store.show(pairing)
            model.showStoredPerson()
        }

        #expect(refreshed == .lookedUpWhileShown)
        #expect(lookups == 1)
    }

    @Test("a lookup that fails for a class table no longer shown shows no alert")
    func aFailedLookupOfAnotherPersonIsSilent() async throws {
        let people = try Self.people(Folder())
        people.store.show(people.ming.id)
        let model = ShownPersonModel(store: people.store) { _, _, _ in
            people.store.show(people.hua.id)
            return nil
        }

        #expect(await model.refresh(semester: "1142", for: testSignIn) {} == .nothingToShow)
        #expect(!model.failures.showsLookupFailed)
    }

    @Test("a lookup that fails for a person removed while it ran shows no alert")
    func lookupOfARemovedPersonFailsSilently() async throws {
        try await Self.withCatalogue(["1151", "1142", "1141"], storedPick: nil) {
            let people = try Self.people(Folder())
            let viewModel = ClassTableViewModel(importedTables: people.store) { _, _, _ in
                #expect(people.store.delete(people.ming.id, for: testSignIn) == .saved)
                return nil
            }
            Self.show(people.ming.id, in: people, on: viewModel)

            await viewModel.refreshShownPerson(for: testSignIn)

            #expect(!viewModel.people.failures.showsLookupFailed)
        }
    }

    @Test("failed rename, delete and refresh saves preserve the table and surface a save error", arguments: ["rename", "delete", "refresh"])
    func failedPersonMutation(operation: String) async throws {
        let folder = Folder()
        let people = try Self.people(folder)
        let viewModel = ClassTableViewModel(importedTables: people.store) { _, _, _ in
            [Self.course("CS1010001", "Updated", semester: "1151")]
        }
        Self.show(people.ming.id, in: people, on: viewModel)
        viewModel.pickSemester("1151", for: await AccountSession.school.startingSignIn)
        let before = try Data(contentsOf: folder.file)
        let shown = people.store.shownTable
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }

        switch operation {
        case "rename":
            viewModel.people.startRenamingPerson()
            viewModel.people.nicknameDraft = "New nickname"
            viewModel.people.saveNickname()
        case "delete":
            viewModel.people.startDeletingPerson()
            viewModel.people.deletePersonInAlert()
        default:
            await viewModel.refreshShownPerson(for: testSignIn)
        }

        #expect(viewModel.people.failures.showsSaveFailed)
        #expect(!viewModel.people.failures.showsLookupFailed)
        #expect(people.store.shownTable == shown)
        #expect(viewModel.shownPerson?.nickname == "Ming")
        #expect(viewModel.courses.map(\.courseName) == ["Data Structures"])
        #expect(try Data(contentsOf: folder.file) == before)
    }

    @Test("a refresh that finishes after reimporting the same course codes cannot replace the new import")
    func refreshAfterSameCodesReimport() async throws {
        let folder = Folder()
        let people = try Self.people(folder)
        let viewModel = ClassTableViewModel(importedTables: people.store) { semester, _, _ in
            _ = try? #require(people.store.add(
                ClassTableShareCode(format: .tigerDuck, studentId: "B11300001", sharedAt: nil, terms: [
                    Term(semester: semester, courseNos: ["CS1010001"]),
                ]),
                nickname: "Ming", courses: [semester: [Self.course("CS1010001", "New import", semester: semester)]],
                importedAt: people.ming.importedAt.addingTimeInterval(1), for: testSignIn
            ))
            return [Self.course("CS1010001", "Older lookup", semester: semester)]
        }
        Self.show(people.ming.id, in: people, on: viewModel)
        viewModel.pickSemester("1151", for: await AccountSession.school.startingSignIn)

        await viewModel.refreshShownPerson(for: testSignIn)

        #expect(people.store.shownPerson?.courses(in: "1151").map(\.courseName) == ["New import"])
        #expect(viewModel.courses.map(\.courseName) == ["New import"])
        #expect(!viewModel.people.failures.showsSaveFailed)
        #expect(!viewModel.people.failures.showsLookupFailed)
    }

    @Test("signing out asks first while unsynced data or imported class tables would go with it, naming each")
    func signOutAsksOnlyWithSomethingToLose() throws {
        let folder = Folder()
        let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
        var asked: [[String]] = []
        var signedOut = 0
        let unsynced = String(localized: "settings_sign_out_unsynced_data")
        let imported = String(localized: "settings_sign_out_imported_tables")

        store.requestSignOut(unsyncedData: false, confirm: { asked.append($0) }, signOut: { signedOut += 1 })
        #expect(asked.isEmpty)
        #expect(signedOut == 1)

        store.requestSignOut(unsyncedData: true, confirm: { asked.append($0) }, signOut: { signedOut += 1 })
        store.add(
            ClassTableShareCode(format: .tigerDuck, studentId: "B11300001", sharedAt: nil, terms: [
                Term(semester: "1151", courseNos: ["CS1010001"]),
            ]),
            nickname: "Ming", courses: [:], for: testSignIn
        )
        store.requestSignOut(unsyncedData: false, confirm: { asked.append($0) }, signOut: { signedOut += 1 })
        store.requestSignOut(unsyncedData: true, confirm: { asked.append($0) }, signOut: { signedOut += 1 })
        #expect(asked == [[unsynced], [imported], [unsynced, imported]])
        #expect(signedOut == 1)
    }
}
