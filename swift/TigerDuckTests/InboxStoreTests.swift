import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct InboxStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private final class Folder {
        let root = FileManager.default.temporaryDirectory.appending(path: "InboxStoreTests-\(UUID().uuidString)")
        var folders: CacheFolders { CacheFolders(root: root) }
        var file: URL { folders.persistentFiles.url("inbox.json") }

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    private static func record(_ id: Int, modified: TimeInterval?, due: TimeInterval = 86_400) -> MoodleAssignmentRecord {
        MoodleAssignmentRecord(
            assignId: id, cmId: id + 9000, courseId: 7, name: "HW \(id)", dueDate: now + due, cutoffDate: nil,
            allowSubmissionsFromDate: nil, intro: "", noSubmissions: false, modified: modified.map { now + $0 }
        )
    }

    private static func note(_ records: [MoodleAssignmentRecord], in store: InboxStore, at now: Date = now, signIn: SignIn = testSignIn) {
        store.note(
            records.map {
                SDAssignment(
                    assignmentId: String($0.assignId), courseNo: "ZZ0000001", courseName: "Algebra", title: $0.name, dueDate: $0.dueDate
                )
            },
            records: records, now: now, for: signIn
        )
    }

    private static func report(_ grades: [(code: String, status: GradeStatus)], grade: String = "A") -> ScoreReport {
        var report = ScoreReport.empty
        report.courses = grades.map {
            CourseGrade(
                index: nil, term: "1151", code: $0.code, name: "Course \($0.code)", credits: 3, creditType: .normal,
                grade: grade, status: $0.status, remark: "", geDimension: nil, distanceLearning: false
            )
        }
        return report
    }

    @Test("the first round's assignments come read, under Moodle's dates")
    func firstRound() {
        let store = InboxStore(folders: Folder().folders)
        Self.note([Self.record(1, modified: -500), Self.record(2, modified: -100)], in: store)

        #expect(store.items.map(\.title) == ["HW 2", "HW 1"])
        #expect(!store.hasUnread)
        #expect(store.items.first?.course == InboxItem.Course(moodleId: 7, courseNo: "ZZ0000001", name: "Algebra"))
    }

    @Test("an assignment of a later round is unread once, dated when Moodle changed it if that was since the last round")
    func laterRound() {
        let store = InboxStore(folders: Folder().folders)
        Self.note([Self.record(1, modified: -500)], in: store)
        let later = Self.now + 3600
        let records = [
            Self.record(1, modified: 50), Self.record(2, modified: 600), Self.record(3, modified: -9000), Self.record(4, modified: nil),
            Self.record(5, modified: 600, due: 1800),
        ]
        Self.note(records, in: store, at: later)
        Self.note(records, in: store, at: later + 60)

        let dates = Dictionary(uniqueKeysWithValues: store.items.map { ($0.title, $0.date) })
        #expect(dates == [
            "HW 1": Self.now - 500, "HW 2": Self.now + 600, "HW 3": later, "HW 4": later, "HW 5": Self.now + 600,
        ])
        #expect(Set(store.items.filter { !$0.isRead }.map(\.title)) == ["HW 2", "HW 3", "HW 4"])
    }

    @Test("news a refresh could not tell is told by the next one, once, also after the app ended")
    func toldAfterTheAppEnded() {
        let folder = Folder()
        var told: [[String]] = []
        let ended = InboxStore(folders: folder.folders) { told.append($0.map(\.title)) }
        Self.note([Self.record(1, modified: -500)], in: ended)
        ended.holdNews()
        Self.note([Self.record(1, modified: -500), Self.record(2, modified: 600)], in: ended, at: Self.now + 3600)
        ended.releaseNews(tells: false)
        #expect(told.isEmpty)

        let next = InboxStore(folders: folder.folders) { told.append($0.map(\.title)) }
        for _ in 0..<2 {
            next.holdNews()
            next.releaseNews()
        }
        #expect(told == [["HW 2"]])
    }

    private static func keepCourses(in store: InboxStore, ignored: Set<String> = []) {
        store.note(courses: [7, 8].map {
            MoodleEnrolledCourse(
                id: $0, fullname: "ZZ000000\($0) Course \($0)", shortname: "", idnumber: "", startDate: nil, endDate: nil
            )
        }, for: testSignIn)
        store.update(for: testSignIn) { document in
            document.courses = document.courses.mapValues {
                InboxItem.Course(moodleId: $0.moodleId, courseNo: "ZZ000000\($0.moodleId)", name: $0.name)
            }
        }
        store.keepChoices(
            marks: AssignmentMarks(archivedIds: [], ignoredCourses: ignored, semester: "1151"),
            customNames: ["ZZ0000007": "Maths"], for: testSignIn
        )
    }

    @Test("a check with only the kept courses lists a new assignment once, and the next full round leaves it alone")
    func assignmentsOfKeptCourses() {
        let store = InboxStore(folders: Folder().folders)
        Self.note([Self.record(1, modified: -500)], in: store)
        Self.keepCourses(in: store)
        let records = [
            Self.record(1, modified: -500), Self.record(2, modified: 600), Self.record(3, modified: 600, due: 1800),
        ]
        store.note(records, now: Self.now + 3600, for: testSignIn)

        #expect(store.items.filter { !$0.isRead }.map(\.title) == ["HW 2"])
        #expect(store.items.first { $0.title == "HW 2" }?.course?.courseNo == "ZZ0000007")
        store.setRead(true, for: testSignIn) { _ in true }
        Self.note(records, in: store, at: Self.now + 7200)
        #expect(store.items.count == 3)
        #expect(!store.hasUnread)
    }

    @Test("a check with only the kept courses lists an ignored course's assignment read, once the choice was kept")
    func assignmentsOfIgnoredCourse() {
        let store = InboxStore(folders: Folder().folders)
        Self.note([Self.record(1, modified: -500)], in: store)
        Self.keepCourses(in: store, ignored: ["1151:ZZ0000007"])
        store.note([Self.record(2, modified: 600)], now: Self.now + 3600, for: testSignIn)
        #expect(store.items.map(\.title) == ["HW 2", "HW 1"])
        #expect(!store.hasUnread)
    }

    @Test("a list kept for a locked phone reads back with its courses and the student's choices")
    func readableWhileLocked() {
        let folder = Folder()
        let store = InboxStore(folders: folder.folders)
        Self.keepCourses(in: store, ignored: ["1151:ZZ0000008", "1142:ZZ0000007"])
        let read = InboxStore(folders: folder.folders).document
        #expect(read == store.document)
        #expect(read.courses.keys.sorted() == [7, 8])
        #expect(read.ignoredCourses == ["ZZ0000008"])
        #expect(read.customNames == ["ZZ0000007": "Maths"])
    }

    @Test("a new assignment that is handed in or ignored comes read")
    func nothingLeftToDo() {
        let store = InboxStore(folders: Folder().folders)
        Self.note([], in: store)
        let records = [1, 2, 3].map { Self.record($0, modified: 10) }
        let assignments = records.map {
            SDAssignment(assignmentId: String($0.assignId), courseNo: "ZZ0000001", courseName: "", title: $0.name, dueDate: $0.dueDate)
        }
        assignments[0].isCompleted = true
        assignments[1].isArchived = true
        store.note(assignments, records: records, now: Self.now + 60, for: testSignIn)
        #expect(store.items.filter { !$0.isRead }.map(\.title) == ["HW 3"])
    }

    @Test("a grade is listed once it follows a first report, and a pending or withdrawn course is not")
    func grades() {
        let store = InboxStore(folders: Folder().folders)
        store.note(Self.report([("A", .graded), ("B", .pending), ("C", .pending)]), now: Self.now, for: testSignIn)
        #expect(store.items.isEmpty)

        let graded = Self.report([("A", .graded), ("B", .graded), ("C", .withdrew)])
        store.note(graded, now: Self.now + 60, for: testSignIn)
        store.note(graded, now: Self.now + 120, for: testSignIn)

        #expect(store.items.map(\.content) == [.termGrade(term: "1151", courseNo: "B")])
        #expect(store.items.map(\.detail) == ["A"])
        #expect(store.items.map(\.date) == [Self.now + 60])
        #expect(store.hasUnread)
    }

    @Test("a grade the school corrected takes the place of the one listed, unread", arguments: [true, false])
    func correctedGrade(isListed: Bool) {
        let store = InboxStore(folders: Folder().folders)
        store.note(Self.report([("A", isListed ? .pending : .graded)], grade: "B"), now: Self.now, for: testSignIn)
        store.note(Self.report([("A", .graded)], grade: "B"), now: Self.now + 60, for: testSignIn)
        store.setRead(true, for: testSignIn) { _ in true }
        #expect(store.items.map(\.detail) == (isListed ? ["B"] : []))

        store.note(Self.report([("A", .graded)], grade: "A"), now: Self.now + 120, for: testSignIn)
        #expect(store.items.map(\.detail) == ["A"])
        #expect(store.items.map(\.date) == [Self.now + 120])
        #expect(store.hasUnread)

        store.note(Self.report([("A", .graded)], grade: "B"), now: Self.now + 180, for: testSignIn)
        store.note(Self.report([("A", .graded)], grade: "B"), now: Self.now + 240, for: testSignIn)
        #expect(store.items.map(\.detail) == ["B"])
        #expect(store.items.map(\.date) == [Self.now + 180])
    }

    @Test("a course the school lists twice in a term is no news twice")
    func courseListedTwice() {
        let store = InboxStore(folders: Folder().folders)
        var report = Self.report([("A", .graded)], grade: "A")
        report.courses += Self.report([("A", .graded)], grade: "B").courses
        store.note(Self.report([("A", .pending)]), now: Self.now, for: testSignIn)
        store.note(report, now: Self.now + 60, for: testSignIn)
        store.setRead(true, for: testSignIn) { _ in true }
        store.note(report, now: Self.now + 120, for: testSignIn)
        #expect(!store.hasUnread)
    }

    @Test("a grade given since the report this device kept is news to a list that has read none")
    func keptReport() {
        let store = InboxStore(folders: Folder().folders)
        let kept = Self.report([("A", .graded)])
        let report = Self.report([("A", .graded), ("B", .graded)])
        store.note(report, replacing: kept, now: Self.now, for: testSignIn)
        #expect(store.items.map(\.title) == ["Course B"])
        #expect(store.hasUnread)
    }

    @Test("a report whose courses are missing is no first list of grades")
    func reportWithoutCourses() {
        let store = InboxStore(folders: Folder().folders)
        store.note(Self.report([("A", .graded)]), replacing: Self.report([]), now: Self.now, for: testSignIn)
        #expect(!store.hasUnread)
    }

    @Test("the student is told of what a refresh lists unread, and of nothing the first one finds")
    func tells() {
        var told: [[String]] = []
        let store = InboxStore(folders: Folder().folders) { told.append($0.map(\.title)) }
        Self.note([Self.record(1, modified: 0)], in: store)
        Self.note([Self.record(1, modified: 0), Self.record(2, modified: 10), Self.record(3, modified: 10, due: 20)], in: store, at: Self.now + 60)
        Self.note([Self.record(1, modified: 0), Self.record(2, modified: 10)], in: store, at: Self.now + 120)
        store.setRead(false, for: testSignIn) { _ in true }
        #expect(told == [["HW 2"]])
    }

    @Test("what overlapping refreshes list is told once, when the last one ends, but for what was read or is gone by then")
    func tellsOnce() {
        var told: [[String]] = []
        let store = InboxStore(folders: Folder().folders) { told.append($0.map(\.title).sorted()) }
        Self.note([], in: store)
        store.note(Self.report([("A", .pending), ("B", .pending)]), now: Self.now, for: testSignIn)

        store.holdNews()
        store.holdNews()
        Self.note([Self.record(1, modified: 10), Self.record(2, modified: 10)], in: store, at: Self.now + 60)
        store.releaseNews()
        store.note(Self.report([("A", .graded), ("B", .pending)]), now: Self.now + 60, for: testSignIn)
        store.setRead(true, for: testSignIn) { $0.title == "HW 1" }
        #expect(told.isEmpty)
        store.releaseNews()
        #expect(told == [["Course A", "HW 2"]])

        store.holdNews()
        store.note(Self.report([("A", .graded), ("B", .graded)]), now: Self.now + 120, for: testSignIn)
        store.update(for: testSignIn) { $0.replace(with: []) }
        store.releaseNews()
        #expect(told.count == 1)
    }

    private static func item(_ id: Int, at offset: TimeInterval, isRead: Bool = false) -> InboxItem {
        InboxItem(content: .announcement(discussionId: id), title: "\(id)", date: now + offset, isRead: isRead)
    }

    @discardableResult
    private static func take(
        _ items: [InboxItem], into document: inout InboxDocument, from source: InboxSource = .moodleNotifications
    ) -> [InboxItem] {
        document.take(items, from: source, now: now, key: { "\($0.title)@\($0.date)" }) { item, _ in item }
    }

    @Test("what a source finds first comes read, and what it finds later is unread, whatever another source found")
    func firstRead() {
        var document = InboxDocument()
        Self.take([Self.item(1, at: 0)], into: &document)
        Self.take([Self.item(1, at: 0), Self.item(2, at: 10)], into: &document)
        Self.take([Self.item(3, at: 20)], into: &document, from: .assignments)
        #expect(document.items == [Self.item(3, at: 20, isRead: true), Self.item(2, at: 10), Self.item(1, at: 0, isRead: true)])
    }

    @Test("a later notification of a listed thing moves it up unread, and an earlier one changes nothing")
    func comesAgain() {
        var document = InboxDocument()
        Self.take([Self.item(1, at: 0), Self.item(2, at: 10)], into: &document)
        Self.take([Self.item(2, at: 5)], into: &document)
        #expect(document.items == [Self.item(2, at: 10, isRead: true), Self.item(1, at: 0, isRead: true)])

        Self.take([Self.item(1, at: 20)], into: &document)
        #expect(document.items == [Self.item(1, at: 20), Self.item(2, at: 10, isRead: true)])
    }

    @Test("only the newest items are kept, and one dropped for its age does not come back")
    func limit() {
        var document = InboxDocument()
        let items = (0..<InboxDocument.limit + 5).map { Self.item($0, at: TimeInterval($0)) }
        Self.take(items, into: &document)
        Self.take(items, into: &document)
        #expect(document.items.count == InboxDocument.limit)
        #expect(document.items.last?.title == "5")
        #expect(!document.items.contains { !$0.isRead })

        let late = Self.item(-1, at: -1)
        #expect(Self.take([late] + items, into: &document).isEmpty)
    }

    /// Devices keep this format, so a change that stops reading it empties every student's list.
    private static let stored = #"""
    {"items": [
      {"content": {"announcement": {"discussionId": 1}}, "title": "Midterm", "date": 4, "isRead": true,
       "course": {"moodleId": 7, "courseNo": "ZZ0000001", "name": "Algebra"}},
      {"content": {"assignment": {"id": 2, "cmId": 20}}, "title": "HW", "date": 3, "isRead": false},
      {"content": {"graded": {"assignmentId": 2, "cmId": 20}}, "title": "HW", "date": 2, "isRead": false},
      {"content": {"termGrade": {"term": "1151", "courseNo": "ZZ0000001"}}, "title": "Algebra", "detail": "A", "date": 1, "isRead": false}
    ], "reads": {"assignments": {"at": 5, "seen": ["2"]}}, "isNewsForum": {"501": true}}
    """#

    @Test("the list a released version stored still reads")
    func storedFormat() throws {
        let document = try JSONDecoder().decode(InboxDocument.self, from: Data(Self.stored.utf8))
        #expect(document.items.map(\.content) == [
            .announcement(discussionId: 1), .assignment(id: 2, cmId: 20), .graded(assignmentId: 2, cmId: 20),
            .termGrade(term: "1151", courseNo: "ZZ0000001"),
        ])
        #expect(document.items.map(\.isRead) == [true, false, false, false])
        #expect(document.items.first?.course?.name == "Algebra")
        #expect(document.items.last?.detail == "A")
        #expect(document.hasSeen("2", from: .assignments))
        #expect(document.isNewsForum == [501: true])
        #expect(try JSONDecoder().decode(InboxDocument.self, from: JSONEncoder().encode(document)) == document)
    }

    @Test("a kind or a source this version does not know, or a missing field, costs no other item")
    func otherVersion() throws {
        let json = Self.stored
            .replacingOccurrences(of: #""assignment": {"id": 2, "cmId": 20}"#, with: #""clubEvent": {"id": 2}"#)
            .replacingOccurrences(of: #""reads": {"#, with: #""reads": {"clubEvents": {"at": 5, "seen": []}, "#)
            .replacingOccurrences(of: #", "isNewsForum": {"501": true}"#, with: "")
        let document = try JSONDecoder().decode(InboxDocument.self, from: Data(json.utf8))
        #expect(document.items.map(\.title) == ["Midterm", "HW", "Algebra"])
        #expect(document.hasSeen("2", from: .assignments))
        #expect(document.isNewsForum.isEmpty)
    }

    @Test("read marks outlive a relaunch, and a sign-out clears the list and its file")
    func storage() {
        let folder = Folder()
        let store = InboxStore(folders: folder.folders)
        store.update(for: testSignIn) { Self.take([Self.item(1, at: 0), Self.item(2, at: 1)], into: &$0) }
        store.setRead(false, for: testSignIn) { $0.title == "2" }
        #expect(InboxStore(folders: folder.folders).items.map(\.isRead) == [false, true])

        for type in SignOutPlan.schoolStores where type == InboxFiles.self {
            type.forgetAccount(in: AccountStorage(folders: folder.folders))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.file.path))
        #expect(SignOutPlan.schoolStores.contains { $0 == InboxStore.self })
    }

    @Test("a round of an account that signed out meanwhile lists nothing")
    func signedOut() {
        let folder = Folder()
        let store = InboxStore(folders: folder.folders)
        Self.note([Self.record(1, modified: -500)], in: store, signIn: endedTestSignIn)
        #expect(store.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.file.path))
    }

    @Test("a file a locked phone keeps shut is not written over, and is read once it opens")
    func lockedFile() throws {
        let folder = Folder()
        InboxStore(folders: folder.folders).update(for: testSignIn) { Self.take([Self.item(1, at: 0)], into: &$0) }
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.file.path)

        let store = InboxStore(folders: folder.folders)
        store.update(for: testSignIn) { Self.take([Self.item(2, at: 1)], into: &$0) }
        store.loadIfUnread()
        #expect(store.items.isEmpty)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.file.path)
        store.loadIfUnread()
        #expect(store.items.map(\.title) == ["1"])
        store.update(for: testSignIn) { Self.take([Self.item(3, at: 2)], into: &$0) }
        #expect(store.items.map(\.title) == ["3", "1"])
    }

    private static func request(_ id: UUID, name: String? = "王小明", withdrawn: Bool = false) -> PenPalAPI.Requests.Received {
        .init(id: id, student: .init(studentId: "B11300009", name: name), receivedAt: now, withdrawn: withdrawn)
    }

    @Test("a pen pal request is listed unread while it waits, the first ones too, and leaves once answered or withdrawn")
    func penPalRequests() {
        var told: [InboxItem] = []
        let store = InboxStore(folders: Folder().folders) { told += $0 }
        let ids = [UUID(), UUID()]
        store.note([Self.request(ids[0]), Self.request(ids[1], name: nil)], for: testSignIn)
        #expect(Set(store.items.map(\.title)) == Set(["王小明", "B11300009"].map { String(format: String(localized: "notification_pen_pal_request"), $0) }))
        #expect(store.items.allSatisfy { !$0.isRead && $0.detail == "B11300009" })
        #expect(told.isEmpty)

        store.setRead(true, for: testSignIn) { $0.content == .penPalRequest(id: ids[0]) }
        store.note([Self.request(ids[0]), Self.request(ids[1], withdrawn: true)], for: testSignIn)
        #expect(store.items.map(\.content) == [.penPalRequest(id: ids[0])])
        #expect(!store.hasUnread)

        store.note([PenPalAPI.Requests.Received](), for: testSignIn)
        #expect(store.items.isEmpty)
    }

    @Test("a pairing is listed only for the student whose step did not make it, and leaves with the pen pal")
    func pairings() {
        let store = InboxStore(folders: Folder().folders)
        func person(_ id: UUID, byMe: Bool?) -> ImportedPerson {
            let allows = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)
            var record = ImportedPerson.PenPal(name: "王小明", pairedAt: Self.now, allowsMe: allows, iAllow: allows)
            record.pairedByMe = byMe
            return ImportedPerson(
                id: id, studentId: "B11300009", nickname: "阿明", importedAt: Self.now, sharedAt: nil, terms: [], penPal: record
            )
        }
        let earlier = person(UUID(), byMe: false), theirs = person(UUID(), byMe: false)
        store.note(penPals: [earlier], for: testSignIn)
        #expect(!store.hasUnread)

        store.note(penPals: [earlier, theirs, person(UUID(), byMe: true), person(UUID(), byMe: nil)], for: testSignIn)
        #expect(store.items.filter { !$0.isRead }.map(\.content) == [.penPalPaired(id: theirs.id)])
        #expect(store.items.count == 2)

        store.note(penPals: [earlier], for: testSignIn)
        #expect(store.items.map(\.content) == [.penPalPaired(id: earlier.id)])
    }
}
