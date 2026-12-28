import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct SchoolDepartmentTests {
    private static let day: TimeInterval = 24 * 60 * 60
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The stored department after a refresh whose fetch does `fetch`, and whether it was asked.
    private static func refresh(
        _ stored: SchoolDepartment?, at now: Date = now, fetch: @escaping () throws -> String?
    ) async -> (stored: SchoolDepartment?, asked: Bool) {
        await withExclusiveRealDefaults {
            let saved = Defaults[.schoolDepartment]
            defer { Defaults[.schoolDepartment, for: testSignIn] = saved }
            Defaults[.schoolDepartment, for: testSignIn] = stored
            var asked = false
            await SchoolRefresh.department(of: "B00000000", for: testSignIn, now: now) { _ in
                asked = true
                return try fetch()
            }
            return (Defaults[.schoolDepartment], asked)
        }
    }

    @Test("the school is asked again 30 days after it named a department and 7 after it named none", arguments: [
        (true, 29.0, false), (true, 30, true), (false, 6, false), (false, 7, true),
    ])
    func askedAgain(isConfirmed: Bool, days: Double, asked: Bool) async {
        let stored = SchoolDepartment(name: "資訊工程系", checkedAt: Self.now - days * Self.day, isConfirmed: isConfirmed)
        #expect(await Self.refresh(stored) { "電機工程系" }.asked == asked)
    }

    @Test("an answer without a department and a server's failure keep the known one and wait")
    func aRefusalKeepsTheName() async {
        let old = SchoolDepartment(name: "資訊工程系", checkedAt: Self.now - 40 * Self.day)
        let kept = SchoolDepartment(name: "資訊工程系", checkedAt: Self.now, isConfirmed: false)
        #expect(await Self.refresh(old) { nil }.stored == kept)
        #expect(await Self.refresh(old) { throw SchoolServerError(status: 500) }.stored == kept)
        #expect(await Self.refresh(nil) { nil }.stored == SchoolDepartment(name: nil, checkedAt: Self.now, isConfirmed: false))
        #expect(await Self.refresh(old) { "電機工程系" }.stored == SchoolDepartment(name: "電機工程系", checkedAt: Self.now))
    }

    @Test("a school that was not reached is asked with the next refresh")
    func notReached() async {
        #expect(await Self.refresh(nil) { throw URLError(.timedOut) }.stored == nil)
        #expect(await Self.refresh(nil) { throw CourseServiceError.notAuthenticated }.stored == nil)
    }

    @Test("the school's name for a department finds it, whatever language the app is in")
    func fromTheSchoolsName() {
        #expect(NTUSTDepartment(schoolName: "資訊工程系") == .cs)
        #expect(NTUSTDepartment(schoolName: "企業管理系") == .ba)
        #expect(NTUSTDepartment(schoolName: "Computer Science") == nil)
        #expect(NTUSTDepartment.cs.courseCode == "CS")
    }
}
