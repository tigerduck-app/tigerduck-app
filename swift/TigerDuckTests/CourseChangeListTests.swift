import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct CourseChangeListTests {
    @Test("the list is sorted, upper case and without repeats, and leaves out free text")
    func listsWellFormedCourseNumbersOnce() {
        let list = CourseChangeList(
            term: "1151", own: ["MA1010001", "cs3001301", "My seminar", ""], classTables: [["CS3001301", "EE1010002"], ["??"]]
        )

        #expect(list.courses == ["CS3001301", "EE1010002", "MA1010001"])
    }

    @Test("past the limit the student's own courses come first, then each class table in order")
    func keepsOwnCoursesPastTheLimit() {
        let numbers = (0..<(CourseChangeList.limit + 10)).map { String(format: "CS%07d", $0) }
        let own = Array(numbers.suffix(5))
        let first = Array(numbers.prefix(CourseChangeList.limit - 5))
        let second = Array(numbers.dropFirst(CourseChangeList.limit - 5).prefix(5))

        let list = CourseChangeList(term: "1151", own: own, classTables: [first, second])

        #expect(list.courses.count == CourseChangeList.limit)
        #expect(Set(list.courses) == Set(own + first))
    }

    @Test("the key follows the term and the courses, not their order")
    func keysTheTermAndTheCourses() {
        let list = CourseChangeList(term: "1151", own: ["CS3001301", "MA1010001"], classTables: [])

        #expect(list.key == CourseChangeList(term: "1151", own: ["MA1010001"], classTables: [["CS3001301"]]).key)
        #expect(list.key != CourseChangeList(term: "1152", own: ["CS3001301", "MA1010001"], classTables: []).key)
        #expect(list.key != CourseChangeList(term: "1151", own: ["CS3001301"], classTables: []).key)
        #expect(list.key.hasPrefix("1151|"))
    }

    @Test("an imported class table's and a pen pal's courses of the current term are listed with the student's own")
    func listsAnImportedClassTable() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "CourseChangeListTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let term = SchoolTerms.ofClasses
        let courses = CourseStore(folders: CacheFolders(root: root.appending(path: "courses")))
        #expect(courses.saveCourses([SDCourse(courseNo: "CS3001301", courseName: "Compilers")], semester: term, for: testSignIn))
        courses.saveUserAddedCourses([SDCourse(courseNo: "MA1010001", courseName: "Calculus", semester: term)], for: testSignIn)
        let imported = ImportedClassTableStore(fileURL: root.appending(path: "imported.json"), signedInStudentId: { "B11300000" })
        let code = ClassTableShareCode(
            format: .tigerDuck, studentId: "B11300001", sharedAt: nil,
            terms: [.init(semester: term, courseNos: ["EE1010002"]), .init(semester: "0991", courseNos: ["PE1010003"])]
        )
        try #require(imported.add(code, nickname: "Ming", courses: [:], for: testSignIn) != nil)
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)
        let penPal = ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: "Hua", importedAt: Date(), sharedAt: nil,
            terms: [.init(semester: term, courseNos: ["CH1010004"], courses: [])],
            penPal: ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        )
        imported.update(for: testSignIn) { $0.append(penPal) }

        let list = CourseChangeList.current(courses: courses, imported: imported)

        #expect(list.term == term)
        #expect(list.courses == ["CH1010004", "CS3001301", "EE1010002", "MA1010001"])
    }
}
