import CryptoKit
import Foundation

nonisolated struct CourseChangeList: Equatable, Sendable {
    static let limit = 2000

    let term: String
    let courses: [String]

    /// Past the limit `own` is listed first and then each of `classTables` in order. A course
    /// number added by hand can be free text, which the backend has no changes for.
    init(term: String, own: [String], classTables: [[String]]) {
        var seen = Set<String>()
        let listed = ([own] + classTables).joined()
            .map { $0.uppercased() }
            .filter { SchoolTerms.isCourseNo($0[...]) && seen.insert($0).inserted }
        self.term = term
        self.courses = listed.prefix(Self.limit).sorted()
    }

    var key: String {
        term + "|" + Data(SHA256.hash(data: Data(courses.joined(separator: ",").utf8))).hexEncodedString()
    }

    @MainActor
    static func current(
        courses: CourseStore = .shared, imported: ImportedClassTableStore = .shared
    ) -> CourseChangeList {
        let term = SchoolTerms.ofClasses
        let own = CanonicalCourseProvider(courses: courses).currentCourses(semester: term)
        let classTables = ImportedPerson.Placement.allCases.flatMap { placement in
            imported.drawn.filter { $0.placement == placement }
        }
        return CourseChangeList(
            term: term,
            own: own.map(\.courseNo),
            classTables: classTables.map { person in person.terms.first { $0.semester == term }?.courseNos ?? [] }
        )
    }
}
