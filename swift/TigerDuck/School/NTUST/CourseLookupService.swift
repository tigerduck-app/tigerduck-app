import Foundation
import os

enum CourseLookupService {
    static let courseSearchAPI = URL.knownGood("https://querycourse.ntust.edu.tw/QueryCourse/api//courses")

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        return SchoolSessions.pinned(config)
    }()

    static let lookupFreshness = FreshnessPolicy(lifetime: 30 * 60)
    /// One refresh looks a course up from several places, and each asks for a fresh answer.
    static let refreshedLookupFreshness = FreshnessPolicy(lifetime: 10)

    struct LookupKey: Hashable {
        let semester: String
        let courseNo: String
        let language: String
    }

    private static let lookups = SharedAnswers<LookupKey, [CourseSearchResult]>()

    static func lookupCourse(
        semester: String,
        courseNo: String,
        language: String = "zh",
        fresh: Bool = false
    ) async throws -> [CourseSearchResult] {
        let key = LookupKey(semester: semester, courseNo: courseNo, language: language)
        return try await kept(key, now: Date(), fresh: fresh) {
            try await search(.forCourseNo(courseNo, semester: semester, language: language))
        }
    }

    static func lookupResult(
        semester: String, courseNo: String, language: String, fresh: Bool
    ) async -> Result<[CourseSearchResult], any Error> {
        do {
            return .success(try await lookupCourse(semester: semester, courseNo: courseNo, language: language, fresh: fresh))
        } catch {
            return .failure(error)
        }
    }

    static func kept(
        _ key: LookupKey,
        now: Date,
        fresh: Bool,
        search: @escaping () async throws -> [CourseSearchResult]
    ) async throws -> [CourseSearchResult] {
        try await lookups.answer(for: key, under: fresh ? refreshedLookupFreshness : lookupFreshness, now: now, ask: search)
    }

    private static let syllabusAPI = URL.knownGood("https://querycourse.ntust.edu.tw/querycourse/api/coursedetials")

    private static let syllabi = SharedAnswers<LookupKey, CourseSyllabus?>()

    static func syllabus(semester: String, courseNo: String, language: String) async throws -> CourseSyllabus? {
        let key = LookupKey(semester: semester, courseNo: courseNo, language: language)
        return try await keptSyllabus(key) {
            let url = syllabusAPI.appending(queryItems: [
                URLQueryItem(name: "semester", value: semester),
                URLQueryItem(name: "course_no", value: courseNo),
                URLQueryItem(name: "language", value: language),
            ])
            let (data, _) = try await session.data(from: url)
            return try decodeSyllabus(data)
        }
    }

    static func keptSyllabus(
        _ key: LookupKey,
        fetch: @escaping () async throws -> CourseSyllabus?
    ) async throws -> CourseSyllabus? {
        try await syllabi.answer(for: key, under: FreshnessPolicy(lifetime: .infinity), ask: fetch)
    }

    /// The first syllabus of the array the service answers. For a course it has no row for, it
    /// answers with the .NET exception for reading row 0 instead, which means no syllabus.
    nonisolated static func decodeSyllabus(_ data: Data) throws -> CourseSyllabus? {
        do {
            return try JSONDecoder().decode([CourseSyllabus].self, from: data).first
        } catch {
            let exception = try? JSONDecoder().decode(ServiceException.self, from: data)
            guard exception?.ClassName == "System.IndexOutOfRangeException" else { throw error }
            return nil
        }
    }

    private nonisolated struct ServiceException: Decodable {
        let ClassName: String
    }

    static func search(_ body: CourseSearchRequest) async throws -> [CourseSearchResult] {
        var request = URLRequest(url: courseSearchAPI)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, _) = try await session.data(for: request)
        return try JSONDecoder().decode([CourseSearchResult].self, from: data)
    }

    nonisolated static func parseNodeToSchedule(_ node: String?) -> [Int: [String]] {
        guard let node, !node.isEmpty else { return [:] }

        // M-F = weekday 1..5; S/U = Sat/Sun; X is the legacy NTUST code for
        // Saturday makeup classes (predates the S/U pair).
        let dayMap: [Character: Int] = [
            "M": 1, "T": 2, "W": 3, "R": 4, "F": 5,
            "S": 6, "U": 7, "X": 6
        ]
        var schedule: [Int: [String]] = [:]

        for item in node.split(separator: ",") {
            let trimmed = item.trimmingCharacters(in: .whitespaces)
            guard let first = trimmed.first else { continue }
            guard let day = dayMap[first] else {
                AppLogger.network.warning("parseNodeToSchedule: unknown day code \(String(first), privacy: .public)")
                continue
            }
            let periodId = String(trimmed.dropFirst())
            guard !periodId.isEmpty else { continue }
            schedule[day, default: []].append(periodId)
        }

        return schedule
    }
}
