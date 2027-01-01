import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct AssignmentGradesTests {
    private static let account = "B11399001"
    private static let now = Date(timeIntervalSince1970: 1_790_600_000)

    @MainActor
    private final class Bench {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let signedIn = TestSignIn()
        lazy var files = TestCache(folders: CacheFolders(root: root)).moodle
        lazy var context = MoodleCacheContext(account: AssignmentGradesTests.account, cache: files, signIn: signedIn.signIn) {
            AssignmentGradesTests.now
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func save(_ items: [MoodleGradeItem], of courseId: Int) {
            context.save(
                MoodleCourseGrades(items: items), fetchedAt: AssignmentGradesTests.now, name: MoodleCourseGrades.cacheName(courseId: courseId)
            )
        }
    }

    private static func item(
        cmId: Int, grade: String? = "92.00", module: String = "assign", number: Int = 0, hidden: Bool = false
    ) -> MoodleGradeItem {
        MoodleGradeItem(
            id: cmId * 10 + number, name: "", type: "mod", module: module, cmid: cmId, grade: grade, maxGrade: 100,
            isHidden: hidden, feedback: "", itemNumber: number
        )
    }

    private static func assignment(cmId: Int) -> SDAssignment {
        SDAssignment(
            assignmentId: "1\(cmId)", courseNo: "CS1", courseName: "", title: "", dueDate: nil,
            moodleUrl: "https://moodle2.ntust.edu.tw/mod/assign/view.php?id=\(cmId)"
        )
    }

    private static func news(cmId: Int, courseId: Int = 11, at date: Date = now) -> InboxItem {
        InboxItem(
            content: .graded(assignmentId: 1, cmId: cmId), title: "",
            course: InboxItem.Course(moodleId: courseId, courseNo: "CS1", name: ""), date: date
        )
    }

    @Test("an assignment is graded once this term's kept report shows its grade, or the news of one came first")
    func graded() {
        let bench = Bench()
        bench.files.replaceMoodleCourseIdMap(
            ["1151CS1": 11, "1151CS2": 12, "1142CS3": 5], enrolled: [11, 12, 5], for: bench.signedIn.signIn
        )
        bench.save([Self.item(cmId: 1), Self.item(cmId: 2, grade: nil), Self.item(cmId: 3, hidden: true)], of: 11)
        bench.save([Self.item(cmId: 4, module: "quiz"), Self.item(cmId: 6, number: 1000)], of: 12)
        bench.save([Self.item(cmId: 7)], of: 5)

        let grades = AssignmentGrades.kept(in: bench.context, news: [Self.news(cmId: 8)], semester: "1151")
        #expect((1...8).filter { grades.isGraded(Self.assignment(cmId: $0)) } == [1, 8])
        #expect(grades.grade(of: Self.assignment(cmId: 1))?.shownGrade == "92")
        #expect(grades.grade(of: Self.assignment(cmId: 8)) == nil)
    }

    @Test("a report read after the news of a grade, without that grade, takes the mark away; one the teacher withholds does not")
    func withdrawn() {
        let report = MoodleCourseGrades(items: [Self.item(cmId: 1, hidden: true), Self.item(cmId: 2, grade: nil), Self.item(cmId: 3, hidden: true)])
        let grades = AssignmentGrades(
            reports: [11: (grades: report, fetchedAt: Self.now), 12: (grades: MoodleCourseGrades(items: []), fetchedAt: Self.now)],
            news: [
                Self.news(cmId: 1, at: Self.now - 60), Self.news(cmId: 2, at: Self.now - 60), Self.news(cmId: 3, at: Self.now + 60),
                Self.news(cmId: 4, at: Self.now - 60), Self.news(cmId: 5, courseId: 12, at: Self.now - 60),
                Self.news(cmId: 6, courseId: 13, at: Self.now - 60),
            ]
        )
        #expect((1...6).filter { grades.isGraded(Self.assignment(cmId: $0)) } == [3, 5, 6])
    }

    @Test("news of a grade has the course's kept report loaded again, unless the report is newer")
    func newsMakesTheReportDue() throws {
        let bench = Bench()
        bench.files.replaceMoodleCourseIdMap(["1151CS1": 11, "1151CS2": 12], enrolled: [11, 12], for: bench.signedIn.signIn)
        for courseId in [11, 12] { bench.save([], of: courseId) }

        let entries = CacheListEntry.moodle(
            in: bench.context,
            news: [Self.news(cmId: 1, courseId: 11, at: Self.now + 60), Self.news(cmId: 2, courseId: 12, at: Self.now - 60)],
            term: "1151"
        )
        let copies = try #require(entries.first { $0.name == "grades" }).copies
        #expect(copies.map(\.id) == [11, 12])
        #expect(copies.map { $0.fetchedAt() } == [nil, Self.now])
    }

    @Test("Home hears of a course's grades whenever they are read, also unchanged")
    func revision() async {
        let bench = Bench()
        var api = MoodleCourseAPI(
            functions: { [MoodleGradeService.gradeItemsFunction] }, forums: { _ in [] }, discussions: { _, _ in [] }, markViewed: { _, _ in }
        )
        let item = Self.item(cmId: 1)
        api.gradeItems = { _ in [item] }
        bench.save([item], of: 11)
        let context = MoodleCacheContext(account: Self.account, cache: bench.files, signIn: bench.signedIn.signIn) { Self.now + 60 }
        let store = MoodleCourseStore(courseId: 11, termCourseIds: [11], context: context, api: api)
        #expect(store.grades.fetchedAt == Self.now)
        let before = AssignmentGradeRevision.shared.value
        await store.refreshGrades()
        #expect(store.grades.fetchedAt == Self.now + 60)
        #expect(AssignmentGradeRevision.shared.value > before)
    }

    @Test("Home hears that the Moodle data was cleared")
    func cleared() async {
        let bench = Bench()
        let before = AssignmentGradeRevision.shared.value
        await MoodleUserData(files: bench.context.cache).clear()
        #expect(AssignmentGradeRevision.shared.value > before)
    }
}
