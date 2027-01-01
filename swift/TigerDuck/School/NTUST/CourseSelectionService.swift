import Foundation
import os
import TigerDuckCore

enum CourseServiceError: LocalizedError {
    case notAuthenticated
    case redirectedToSSO(landedHost: String)
    case noCourseData
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return String(localized: "common_not_signed_in")
        case .redirectedToSSO: return String(localized: "error_session_expired")
        case .noCourseData: return String(localized: "error_courses_unavailable")
        case .networkError(let e): return String(format: String(localized: "error_network_format"), e.localizedDescription)
        }
    }
}

enum CourseSelectionService {
    typealias LiveAnswer = (courseNos: [String], at: Date)

    static let courseSelectionRoot = URL.knownGood("https://courseselection.ntust.edu.tw/")

    static func fetchEnrolledCourseNos(
        session: URLSession,
        studentId: String,
        password: String,
        forceRefresh: Bool = false,
        for signIn: SignIn
    ) async throws -> (courseNos: [String], withdrawn: [String], live: Bool) {
        let semester = SemesterCatalog.selectionSemesterCode()
        if !forceRefresh, let cached = loadEnrolledCoursesCache(studentId: studentId, semester: semester) {
            return (cached, [], false)
        }

        if !(try await NTUSTSessionManager.shared.probeCookiesValid(using: session, for: signIn)) {
            let loggedIn = try await SSOLoginService.ensureServiceLogin(
                session: session,
                serviceURL: courseSelectionRoot,
                studentId: studentId,
                password: password,
                for: signIn
            )
            guard loggedIn else { throw CourseServiceError.notAuthenticated }
        }

        let read = { try await listPage($0, session: session, studentId: studentId, password: password, for: signIn) }
        let first = try await read(ListPage.termInSession)
        let linked = Self.linkedLists(inListPage: first)
        // Without its term the next term's list may hold either term, and so may the first.
        if case .some(.none) = linked[.nextTerm] { throw CourseServiceError.noCourseData }
        guard let page = page(for: semester, linked: linked) else { return ([], [], false) }
        let list = page == .termInSession ? first : try await read(page)
        let courses = Self.courses(inListPage: list)
        if signIn.isCurrent {
            if courses.enrolled.isEmpty, !courses.withdrawn.isEmpty { invalidateEnrolledCoursesCache(for: studentId) }
            saveEnrolledCoursesCache(
                studentId: studentId, semester: semester, courseNos: courses.enrolled, rooms: CourseListTimetable.rooms(in: list)
            )
        }
        return (courses.enrolled, courses.withdrawn, true)
    }

    /// The rows carry no term, so only the page they came from says whose they are: another of the
    /// site's lists in its place is no answer.
    private static func listPage(
        _ page: ListPage, session: URLSession, studentId: String, password: String, for signIn: SignIn
    ) async throws -> String {
        let (html, landed) = try await signedInPage(
            page.url, session: session, studentId: studentId, password: password, for: signIn
        )
        let path = landed?.path.lowercased() ?? ""
        guard !path.hasPrefix("/chooselist/") || path == page.url.path.lowercased() else { throw CourseServiceError.noCourseData }
        return html
    }

    /// The page `url` ends on, signing in again when it came from another host (ssoam2, or the campus
    /// portal a lapsed course-selection session is sent to) or as an SSO login body served inline
    /// with HTTP 200. Either way the regex would fall through to "no courses".
    private static func signedInPage(
        _ url: URL, session: URLSession, studentId: String, password: String, for signIn: SignIn
    ) async throws -> (html: String, landed: URL?) {
        let (data, response) = try await session.data(from: url)
        try SchoolServerError.check(response)
        guard let html = String(data: data, encoding: .utf8) else {
            throw CourseServiceError.noCourseData
        }
        let landedElsewhere = (response as? HTTPURLResponse)?.url?.host != url.host
        let bodyIsSSO = HTMLParser.looksLikeSSOLoginBody(html)
        guard landedElsewhere || bodyIsSSO else { return (html, response.url) }

        let landedHost = AppLogger.landedHost(response.url, service: url)
        var outcome = AppLogger.BounceOutcome.failed
        defer {
            AppLogger.serviceBounce(service: "courseList", landedHost: landedHost, ssoBody: bodyIsSSO, outcome: outcome)
        }
        NTUSTSessionManager.shared.dropServiceCookies(for: url)
        let loggedIn = try await SSOLoginService.ensureServiceLogin(
            session: session,
            serviceURL: courseSelectionRoot,
            studentId: studentId,
            password: password,
            for: signIn
        )
        guard loggedIn else { throw CourseServiceError.notAuthenticated }

        let (retryData, retryResponse) = try await session.data(from: url)
        try SchoolServerError.check(retryResponse)
        guard let retryHTML = String(data: retryData, encoding: .utf8) else {
            throw CourseServiceError.noCourseData
        }
        let retryHost = (retryResponse as? HTTPURLResponse)?.url?.host
        if retryHost != url.host || HTMLParser.looksLikeSSOLoginBody(retryHTML) {
            outcome = .bouncedAgain
            throw CourseServiceError.redirectedToSSO(landedHost: AppLogger.landedHost(retryResponse.url, service: url))
        }
        outcome = .recovered
        return (retryHTML, retryResponse.url)
    }

    /// D03 appears once the next term's selection opens.
    nonisolated enum ListPage: String, CaseIterable {
        case termInSession = "D01"
        case summer = "D02"
        case nextTerm = "D03"

        var url: URL {
            switch self {
            case .termInSession: URL.knownGood("https://courseselection.ntust.edu.tw/ChooseList/D01/D01")
            case .summer: URL.knownGood("https://courseselection.ntust.edu.tw/ChooseList/D02/D02")
            case .nextTerm: URL.knownGood("https://courseselection.ntust.edu.tw/ChooseList/D03/D03")
            }
        }
    }

    nonisolated static func linkedLists(inListPage html: String) -> [ListPage: String?] {
        Dictionary(html.matches(of: /href="\/ChooseList\/(D\d+)\/D\d+"[^>]*>([^<]*)/).compactMap { link in
            ListPage(rawValue: String(link.1)).map { page in
                (page, link.2.firstMatch(of: /\((\d{3}[12H])\)/).map { String($0.1) })
            }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// D01 serves the open term until the next term's list appears, then keeps the term before it.
    /// The menu has given the summer list no term so far.
    nonisolated static func page(for semester: String, linked: [ListPage: String?]) -> ListPage? {
        if let named = linked.first(where: { $0.value == semester }) { return named.key }
        if AcademicTerm(code: semester)?.season == .summer, let summerTerm = linked[.summer] {
            return summerTerm == nil ? .summer : nil
        }
        if case .some(.some) = linked[.termInSession] { return nil }
        guard case let nextTerm?? = linked[.nextTerm] else { return .termInSession }
        return semester == AcademicTerm.previousRegularCode(nextTerm) ? .termInSession : nil
    }

    /// NTUST's course-number shape: a head, then six or seven letters or digits. The head is `3` and
    /// two letters, two letters, or `3` and one letter, as for a course taken at NTU or NTNU
    /// (https://github.com/tigerduck-app/tigerduck-app/issues/766).
    nonisolated static func isCourseNo(_ text: Substring) -> Bool {
        text.wholeMatch(of: /(?:3[A-Z]{2}|[A-Z]{2}|3[A-Z])[A-Z0-9]{6,7}/) != nil
    }

    /// The list keeps a course withdrawn from in the second round, with the note in a cell of its row.
    nonisolated static func courses(inListPage html: String) -> (enrolled: [String], withdrawn: [String]) {
        var courses: (enrolled: [String], withdrawn: [String]) = ([], [])
        for row in Markup.withoutComments(html).matches(of: /<tr>\s*<td>\s*([A-Z0-9]+)\s*<\/td>((?:(?!<\/?tr)[\s\S])*)/)
        where isCourseNo(row.1) {
            if row.2.matches(of: /<td[^>]*>([\s\S]*?)<\/td>/).contains(where: { isWithdrawnNote($0.1) }) {
                courses.withdrawn.append(String(row.1))
            } else {
                courses.enrolled.append(String(row.1))
            }
        }
        return courses
    }

    /// The site's menu links to the withdrawal page in the same words, so a link is no note.
    nonisolated private static func isWithdrawnNote(_ cell: Substring) -> Bool {
        !cell.contains(/<(?:a|button|input)\b/.ignoresCase()) && Markup.text(String(cell)) == NTUSTScoreParser.withdrawnNote
    }

    nonisolated static func needsSchoolSession(studentId: String, semester: String) -> Bool {
        semester == SemesterCatalog.selectionSemesterCode()
            && loadEnrolledCoursesCache(studentId: studentId, semester: semester) == nil
    }

    nonisolated static let enrolledCoursesFreshness = FreshnessPolicy(lifetime: 86_400)

    nonisolated private static let enrolledCoursesCacheKey = "enrolledCourseNosCache"

    nonisolated private static let cacheLock = OSAllocatedUnfairLock()

    nonisolated private struct CachedCourseNos: Codable {
        let courseNos: [String]
        let cachedAt: TimeInterval
        let rooms: CourseListTimetable.Rooms?
    }

    nonisolated static func invalidateEnrolledCoursesCache(for studentId: String? = nil) {
        cacheLock.withLock {
            let defaults = AppUserDefaults.standard
            guard let studentId else {
                defaults.removeObject(forKey: enrolledCoursesCacheKey)
                return
            }
            var dict = readCacheDict()
            dict = dict.filter { !$0.key.hasPrefix("\(studentId):") }
            writeCacheDict(dict)
        }
    }

    nonisolated private static func loadEnrolledCoursesCache(studentId: String, semester: String) -> [String]? {
        lastAnswer(studentId: studentId, semester: semester)?.courseNos
    }

    nonisolated static func lastAnswer(studentId: String, semester: String) -> LiveAnswer? {
        cacheLock.withLock {
            let dict = readCacheDict()
            guard let entry = dict["\(studentId):\(semester)"] else { return nil }
            let cachedAt = Date(timeIntervalSince1970: entry.cachedAt)
            guard enrolledCoursesFreshness.isFresh(storedAt: cachedAt) else { return nil }
            return (entry.courseNos, cachedAt)
        }
    }

    nonisolated static func lastRooms(studentId: String, semester: String) -> ListedRooms {
        cacheLock.withLock {
            guard let entry = readCacheDict()["\(studentId):\(semester)"] else { return ListedRooms() }
            let isFresh = enrolledCoursesFreshness.isFresh(storedAt: Date(timeIntervalSince1970: entry.cachedAt))
            return ListedRooms(byCourse: entry.rooms ?? [:], isFresh: isFresh)
        }
    }

    nonisolated static func saveEnrolledCoursesCache(
        studentId: String, semester: String, courseNos: [String], rooms: CourseListTimetable.Rooms = [:]
    ) {
        guard !courseNos.isEmpty else { return }
        cacheLock.withLock {
            var dict = readCacheDict()
            dict["\(studentId):\(semester)"] = CachedCourseNos(
                courseNos: courseNos, cachedAt: Date().timeIntervalSince1970, rooms: rooms
            )
            writeCacheDict(dict)
        }
    }

    nonisolated private static func readCacheDict() -> [String: CachedCourseNos] {
        guard let data = AppUserDefaults.standard.data(forKey: enrolledCoursesCacheKey),
              let dict = try? JSONDecoder().decode([String: CachedCourseNos].self, from: data) else {
            return [:]
        }
        return dict
    }

    nonisolated private static func writeCacheDict(_ dict: [String: CachedCourseNos]) {
        let defaults = AppUserDefaults.standard
        if dict.isEmpty {
            defaults.removeObject(forKey: enrolledCoursesCacheKey)
            return
        }
        if let data = try? JSONEncoder().encode(dict) {
            defaults.set(data, forKey: enrolledCoursesCacheKey)
        }
    }

    nonisolated static func currentSemesterCode() -> String {
        semesterCode(on: AppClock.now())
    }

    nonisolated static func semesterCode(on day: Date, calendar: AcademicCalendar = .cached) -> String {
        calendar.currentTerm(on: day)?.code ?? AcademicTerm.estimated(on: day).code
    }
}
