import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct CourseLookupCacheTests {
    @Test("a lookup is kept for 30 minutes per term, course and language, and fresh asks again after 10 seconds")
    func lookupsAreKept() async throws {
        var calls = 0
        let search = { () async throws -> [CourseSearchResult] in
            calls += 1
            return []
        }
        let key = CourseLookupService.LookupKey(semester: "1151", courseNo: "T\(UUID().uuidString)", language: "zh")
        let start = Date()

        _ = try await CourseLookupService.kept(key, now: start, fresh: false, search: search)
        _ = try await CourseLookupService.kept(key, now: start + 29 * 60, fresh: false, search: search)
        #expect(calls == 1)

        _ = try await CourseLookupService.kept(key, now: start + 31 * 60, fresh: false, search: search)
        _ = try await CourseLookupService.kept(key, now: start + 31 * 60 + 9, fresh: true, search: search)
        #expect(calls == 2)
        _ = try await CourseLookupService.kept(key, now: start + 31 * 60 + 11, fresh: true, search: search)
        #expect(calls == 3)

        let english = CourseLookupService.LookupKey(semester: "1151", courseNo: key.courseNo, language: "en")
        _ = try await CourseLookupService.kept(english, now: start + 31 * 60, fresh: false, search: search)
        #expect(calls == 4)
    }

    @Test("a failed lookup is not kept")
    func failuresAreNotKept() async throws {
        let key = CourseLookupService.LookupKey(semester: "1151", courseNo: "T\(UUID().uuidString)", language: "zh")
        let now = Date()
        await #expect(throws: URLError.self) {
            try await CourseLookupService.kept(key, now: now, fresh: false) { throw URLError(.timedOut) }
        }
        var calls = 0
        _ = try await CourseLookupService.kept(key, now: now, fresh: false) {
            calls += 1
            return []
        }
        #expect(calls == 1)
    }

    @Test("a refresh that fails leaves the lookup kept before it")
    func failedRefreshKeepsTheEarlierLookup() async throws {
        let key = CourseLookupService.LookupKey(semester: "1151", courseNo: "T\(UUID().uuidString)", language: "zh")
        let start = Date()
        _ = try await CourseLookupService.kept(key, now: start, fresh: false) { [] }

        await #expect(throws: URLError.self) {
            try await CourseLookupService.kept(key, now: start + 60, fresh: true) { throw URLError(.timedOut) }
        }

        #expect(try await CourseLookupService.kept(key, now: start + 61, fresh: false) { throw URLError(.timedOut) }.isEmpty)
    }

    @Test("two refreshes asking at once for one course share the lookup")
    func concurrentLookupsShareOneSearch() async throws {
        let key = CourseLookupService.LookupKey(semester: "1151", courseNo: "T\(UUID().uuidString)", language: "zh")
        var calls = 0
        let search = { () async throws -> [CourseSearchResult] in
            calls += 1
            try await Task.sleep(for: .milliseconds(50))
            return []
        }
        async let first = CourseLookupService.kept(key, now: Date(), fresh: true, search: search)
        async let second = CourseLookupService.kept(key, now: Date(), fresh: true, search: search)
        _ = try await (first, second)
        #expect(calls == 1)
    }

    @Test("a term's Moodle courses are the stored ids written with its code")
    func moodleCoursesOfATerm() {
        let ids = ["1151CS1001301": 12, "1151CS1001302": 11, "1151AS1001302": 11, "1142CS1001301": 9, "sandbox": 3]
        #expect(CourseLookup.moodleCourseIds(semester: "1151", in: ids) == [11, 12])
        #expect(CourseLookup.moodleCourseIds(semester: "1152", in: ids).isEmpty)
    }
}
