import Foundation
#if os(iOS)
import SwiftUI
import UIKit
#endif
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
struct MoodleMemberCoursesTests {
    private nonisolated static let courseId = 20119
    private nonisolated static let ownId = 42

    nonisolated static func moodle(_ id: Int, _ idnumber: String, _ fullname: String) -> MoodleEnrolledCourse {
        MoodleEnrolledCourse(id: id, fullname: fullname, shortname: "", idnumber: idnumber, startDate: nil, endDate: nil)
    }

    nonisolated static func member(_ id: Int, _ fullName: String) -> MoodleMember {
        MoodleMember(
            id: id, fullName: fullName, idNumber: nil, email: nil, groups: [], roles: [], pictureURL: nil,
            description: "", interests: [], fields: []
        )
    }

    private nonisolated static let me = member(ownId, "B11399001 @ Tiger Duck")
    private nonisolated static let classmate = member(43, "B11399002 @ Duck Tiger")
    private nonisolated static let thisCourse = moodle(courseId, "1141CS1001301", "CS1001301 Data Structures")
    private nonisolated static let algorithms = moodle(30001, "1141CS2001301", "CS2001301 Algorithms")

    private static func classCourse(_ courseNo: String, _ name: String, by instructor: String, in semester: String) -> CourseStore.Course {
        CourseStore.Course(courseNo: courseNo, courseName: name, instructor: instructor, semester: semester)
    }

    private static func table(_ terms: [String: [CourseStore.Course]] = [:]) -> (String) -> [CourseStore.Course] {
        { terms[$0] ?? [] }
    }

    private final class Site: @unchecked Sendable {
        private let lock = NSLock()
        private var _functions: Set<String> = [
            MoodleCourseMembersService.membersFunction, MoodleEnrolledCoursesService.usersCoursesFunction,
        ]
        private var _shared: [MoodleEnrolledCourse] = []
        private var _ownId: Int? = MoodleMemberCoursesTests.ownId
        private var _calls: [Int] = []

        func set(functions: Set<String>? = nil, shared: [MoodleEnrolledCourse]? = nil) {
            lock.withLock {
                if let functions { _functions = functions }
                if let shared { _shared = shared }
            }
        }

        func setOwnId(_ id: Int?) {
            lock.withLock { _ownId = id }
        }

        var calls: [Int] { lock.withLock { _calls } }

        func api(before: @escaping @Sendable () async throws -> Void = {}) -> MoodleCourseAPI {
            MoodleCourseAPI(
                functions: { self.lock.withLock { self._functions } },
                forums: { _ in [] },
                discussions: { _, _ in [] },
                markViewed: { _, _ in },
                members: { _ in
                    MoodleMemberList(
                        ownId: self.lock.withLock { self._ownId },
                        members: [MoodleMemberCoursesTests.me, MoodleMemberCoursesTests.classmate]
                    )
                },
                sharedCourses: { userId in
                    self.lock.withLock { self._calls.append(userId) }
                    try await before()
                    return self.lock.withLock { self._shared }
                }
            )
        }
    }

    @MainActor
    private final class Folder {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MoodleMemberCoursesTests-\(UUID().uuidString)", isDirectory: true)
        lazy var cache = TestCache(
            cacheDir: root.appendingPathComponent("cache", isDirectory: true),
            persistentDir: root.appendingPathComponent("persistent", isDirectory: true)
        )

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    private static func store(
        _ folder: Folder,
        site: Site,
        account: String = "B11399001",
        signedIn: TestSignIn = TestSignIn(),
        before: @escaping @Sendable () async throws -> Void = {}
    ) -> MoodleCourseStore {
        MoodleCourseStore(
            courseId: courseId,
            termCourseIds: [courseId],
            context: MoodleCacheContext(account: account, cache: folder.cache.moodle, signIn: signedIn.signIn),
            api: site.api(before: before),
            courses: folder.cache.courses
        )
    }

    private static func ownCourses(_ courses: [MoodleEnrolledCourse], in folder: Folder) {
        folder.cache.moodle.replaceMoodleCourseIdMap(
            AssignmentRecords.moodleCourseIdMap(courses), enrolled: Set(courses.map(\.id)), for: testSignIn
        )
    }

    private static func kept(_ folder: Folder, account: String = "B11399001") -> [MoodleEnrolledCourse]? {
        folder.cache.moodle.loadMoodleData([MoodleEnrolledCourse].self, name: "members/43/courses", account: account)?.value
    }

    @Test("courses in common list by term, newest first, under the class table's name, and leave out the page's course")
    func byTerm() {
        let calculus = Self.classCourse("MA1001301", "微積分（一）", by: "Lin", in: "1131")
        calculus.customName = "Calculus"
        let classTable = Self.table([
            "1141": [
                Self.classCourse("CS2001301", "Algorithms", by: "Wang", in: "1141"),
                Self.classCourse("CS3001302", "Operating Systems", by: "", in: "1141"),
            ],
            "1132": [Self.classCourse("CS1002301", "Introduction to Computers", by: "Chen", in: "1132")],
            "1131": [calculus],
        ])
        let shared = [
            Self.thisCourse,
            Self.moodle(10001, "1131MA1001301", "MA1001301 微積分（一）"),
            Self.moodle(30002, "1141GE3105701", "GE3105701 Ethics"),
            Self.moodle(20001, "1132CS1002301", "CS1002301 計算機概論"),
            Self.moodle(30003, "1141CS3001301", "CS3001301 CS3001302 作業系統"),
            Self.moodle(20500, "113hPE1001301", "PE1001301 Swimming"),
            Self.moodle(30001, "1141CS2001301", "CS2001301 演算法"),
        ]

        let terms = MoodleCommonTerm.terms(of: shared, besides: Self.courseId, classTable: classTable)

        #expect(terms == [
            MoodleCommonTerm(term: "1141", courses: [
                MoodleCommonCourse(id: 30001, name: "Algorithms", details: ["CS2001301", "Wang"], courseNo: "CS2001301"),
                MoodleCommonCourse(id: 30002, name: "Ethics", details: ["GE3105701"], courseNo: "GE3105701"),
                MoodleCommonCourse(id: 30003, name: "Operating Systems", details: ["CS3001302"], courseNo: "CS3001302"),
            ]),
            MoodleCommonTerm(term: "113H", courses: [
                MoodleCommonCourse(id: 20500, name: "Swimming", details: ["PE1001301"], courseNo: "PE1001301"),
            ]),
            MoodleCommonTerm(term: "1132", courses: [
                MoodleCommonCourse(
                    id: 20001, name: "Introduction to Computers", details: ["CS1002301", "Chen"], courseNo: "CS1002301"
                ),
            ]),
            MoodleCommonTerm(term: "1131", courses: [
                MoodleCommonCourse(id: 10001, name: "Calculus", details: ["MA1001301", "Lin"], courseNo: "MA1001301"),
            ]),
        ])
    }

    @Test("a member who shares only the page's course, or whom Moodle lists in nothing, has no courses in common")
    func nothingInCommon() {
        #expect(MoodleCommonTerm.terms(of: [Self.thisCourse], besides: Self.courseId, classTable: Self.table()).isEmpty)
        #expect(MoodleCommonTerm.terms(of: [], besides: Self.courseId, classTable: Self.table()).isEmpty)
    }

    @Test("a course whose Moodle id names no term lists after every term, under Moodle's name and without a course number")
    func courseWithoutTerm() {
        let shared = [
            Self.moodle(900, "", "Department Notices"),
            Self.moodle(901, "2025ORIENT", "Orientation 2025"),
            Self.moodle(902, "DEPTCS", "CS Department News"),
            Self.algorithms,
        ]

        let terms = MoodleCommonTerm.terms(of: shared, besides: Self.courseId, classTable: Self.table())

        #expect(terms.map(\.term) == ["1141", nil])
        #expect(terms.last?.courses == [
            MoodleCommonCourse(id: 902, name: "CS Department News", details: [], courseNo: nil),
            MoodleCommonCourse(id: 900, name: "Department Notices", details: [], courseNo: nil),
            MoodleCommonCourse(id: 901, name: "Orientation 2025", details: [], courseNo: nil),
        ])
    }

    @Test("the account's own page asks Moodle for nothing and lists no courses in common")
    func yourself() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.me)

        #expect(site.calls.isEmpty)
        #expect(store.memberCourses.terms(with: Self.me).isEmpty)
    }

    @Test("until the member list names the account, no page asks Moodle or lists courses in common, not even kept ones")
    func accountNotNamedYet() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms])
        let named = Self.store(folder, site: site)
        await named.refreshMembers()
        await named.memberCourses.refresh(with: Self.classmate)
        #expect(!named.memberCourses.terms(with: Self.classmate).isEmpty)

        let unnamed = Site()
        unnamed.setOwnId(nil)
        unnamed.set(shared: [Self.thisCourse, Self.algorithms])
        let elsewhere = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: elsewhere)
        let neverListed = Self.store(elsewhere, site: unnamed)
        await neverListed.memberCourses.refresh(with: Self.me)
        let listedWithoutAccount = Self.store(folder, site: unnamed)
        await listedWithoutAccount.refreshMembers()
        await listedWithoutAccount.memberCourses.refresh(with: Self.me)
        await listedWithoutAccount.memberCourses.refresh(with: Self.classmate)

        #expect(unnamed.calls.isEmpty)
        #expect(neverListed.memberCourses.terms(with: Self.me).isEmpty)
        #expect(listedWithoutAccount.memberCourses.terms(with: Self.me).isEmpty)
        #expect(listedWithoutAccount.memberCourses.terms(with: Self.classmate).isEmpty)
    }

    @Test("a member's courses the account is not enrolled in, such as an open one, are neither listed nor kept")
    func onlyCoursesBothAreIn() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms, Self.moodle(777, "1141GE0000001", "GE0000001 Open Lectures")])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.classmate)

        #expect(store.memberCourses.terms(with: Self.classmate) == [MoodleCommonTerm(term: "1141", courses: [
            MoodleCommonCourse(id: 30001, name: "Algorithms", details: ["CS2001301"], courseNo: "CS2001301"),
        ])])
        #expect(Self.kept(folder)?.map(\.id) == [Self.courseId, 30001])
    }

    @Test("a course both are in that has no Moodle id number lists after the terms, and one only the member is in stays out")
    func sharedCourseWithoutIdNumber() async {
        let folder = Folder()
        let notices = Self.moodle(900, "", "Department Notices")
        Self.ownCourses([Self.thisCourse, Self.algorithms, notices], in: folder)
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms, notices, Self.moodle(901, "", "Club Notices")])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.classmate)

        #expect(store.memberCourses.terms(with: Self.classmate) == [
            MoodleCommonTerm(term: "1141", courses: [
                MoodleCommonCourse(id: 30001, name: "Algorithms", details: ["CS2001301"], courseNo: "CS2001301"),
            ]),
            MoodleCommonTerm(term: nil, courses: [
                MoodleCommonCourse(id: 900, name: "Department Notices", details: [], courseNo: nil),
            ]),
        ])
        #expect(Self.kept(folder)?.map(\.id) == [Self.courseId, 30001, 900])
    }

    @Test("without the account's enrolled course list, even with its id map, nothing is asked, kept or listed until it is there")
    func ownListMissing() async {
        let folder = Folder()
        folder.cache.folders.persistentFiles.save(
            AssignmentRecords.moodleCourseIdMap([Self.thisCourse, Self.algorithms]), to: "moodle_course_id_map.json"
        )
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.classmate)

        #expect(site.calls.isEmpty)
        #expect(Self.kept(folder) == nil)
        #expect(store.memberCourses.terms(with: Self.classmate).isEmpty)

        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        await store.memberCourses.refresh(with: Self.classmate)
        #expect(site.calls == [43])
        #expect(!store.memberCourses.terms(with: Self.classmate).isEmpty)
    }

    @Test("a member's courses in common come from Moodle, show from the account's cache the next time and go at its sign-out")
    func keptForTheAccount() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.classmate)

        let expected = [MoodleCommonTerm(term: "1141", courses: [
            MoodleCommonCourse(id: 30001, name: "Algorithms", details: ["CS2001301"], courseNo: "CS2001301"),
        ])]
        #expect(site.calls == [43])
        #expect(store.memberCourses.terms(with: Self.classmate) == expected)
        let reopened = Self.store(folder, site: Site())
        #expect(reopened.memberCourses.terms(with: Self.classmate) == expected)
        let otherAccount = Self.store(folder, site: Site(), account: "B11399002")
        #expect(otherAccount.memberCourses.terms(with: Self.classmate).isEmpty)

        // On iOS 26.5 the full sign-out's removal of the browser's WebKit store can crash the test process.
        MoodleFiles.forgetAccount(in: AccountStorage(folders: folder.cache.folders))
        #expect(Self.kept(folder) == nil)
        #expect(Self.store(folder, site: Site()).memberCourses.terms(with: Self.classmate).isEmpty)
    }

    @Test("the courses are grouped again only when the member's courses or the class table change")
    func groupedOncePerChange() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        folder.cache.courses.saveCourses(
            [Self.classCourse("CS2001301", "Algorithms", by: "Wang", in: "1141")], semester: "1141", for: testSignIn
        )
        let site = Site()
        site.set(shared: [Self.thisCourse, Self.algorithms])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()
        await store.memberCourses.refresh(with: Self.classmate)
        let names = { store.memberCourses.terms(with: Self.classmate).flatMap(\.courses).map(\.name) }
        #expect(names() == ["Algorithms"])

        let anotherCourseStore = CourseStore(folders: folder.cache.folders)
        anotherCourseStore.saveCourses(
            [Self.classCourse("CS2001301", "Advanced Algorithms", by: "Wang", in: "1141")], semester: "1141", for: testSignIn
        )
        #expect(names() == ["Algorithms"])

        folder.cache.courses.filesChangedElsewhere()
        #expect(names() == ["Advanced Algorithms"])
        site.set(shared: [Self.thisCourse])
        await store.memberCourses.refresh(with: Self.classmate)
        #expect(names().isEmpty)
    }

    @Test("courses in common that land after a sign-out are neither shown nor kept")
    func signOutWhileFetching() async throws {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let signedIn = TestSignIn()
        let answer = ManualSleeper()
        let site = Site()
        site.set(shared: [Self.algorithms])
        let store = Self.store(folder, site: site, signedIn: signedIn) { await answer.sleep(for: .zero) }
        await store.refreshMembers()

        let refresh = Task { await store.memberCourses.refresh(with: Self.classmate) }
        try await answer.waitUntilArmed()
        signedIn.signOut()
        await answer.fire()
        await refresh.value

        #expect(store.memberCourses.terms(with: Self.classmate).isEmpty)
        #expect(Self.kept(folder) == nil)
    }

    @Test("a site that does not allow the call is asked nothing and keeps nothing, so the next open asks again")
    func gatedByFunctions() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let site = Site()
        site.set(functions: [MoodleCourseMembersService.membersFunction], shared: [Self.algorithms])
        let store = Self.store(folder, site: site)
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.classmate)

        #expect(site.calls.isEmpty)
        #expect(store.memberCourses.feed(of: Self.classmate).fetchedAt == nil)
        #expect(Self.kept(folder) == nil)
        #expect(store.memberCourses.terms(with: Self.classmate).isEmpty)

        site.set(functions: [MoodleCourseMembersService.membersFunction, MoodleEnrolledCoursesService.usersCoursesFunction])
        await store.memberCourses.refresh(with: Self.classmate)
        #expect(site.calls == [43])
    }

    @Test("an ask that fails keeps nothing, so the next open asks again, and the page lists no courses in common")
    func failedAskKeepsNothing() async {
        let folder = Folder()
        Self.ownCourses([Self.thisCourse, Self.algorithms], in: folder)
        let site = Site()
        site.set(shared: [Self.algorithms])
        let store = Self.store(folder, site: site) { throw MoodleWebserviceError.transientNetwork(underlying: "offline") }
        await store.refreshMembers()

        await store.memberCourses.refresh(with: Self.classmate)

        #expect(site.calls == [43])
        #expect(store.memberCourses.feed(of: Self.classmate).fetchedAt == nil)
        #expect(Self.kept(folder) == nil)
        #expect(store.memberCourses.terms(with: Self.classmate).isEmpty)
    }
}

struct MoodleUsersCoursesServiceTests {
    private static let site = URL(string: "https://moodle-stub.invalid")!

    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return URLSession(configuration: config)
    }

    private static func endpoint(token: String) -> URL {
        URL(string: "https://moodle-stub.invalid/webservice/rest/server.php?moodlewsrestformat=json"
            + "&wsfunction=\(MoodleEnrolledCoursesService.usersCoursesFunction)&wstoken=\(token)")!
    }

    static let answer = #"""
    [
      {"id": 30001, "shortname": "Algorithms", "fullname": "CS2001301 Algorithms", "displayname": "CS2001301 Algorithms",
       "idnumber": "1141CS2001301", "visible": 1, "format": "topics", "startdate": 1788192000, "enddate": 1799596800},
      {"id": 900, "shortname": "Notices", "fullname": "Department Notices", "idnumber": "", "startdate": 0, "enddate": 0}
    ]
    """#

    @Test("a member's courses ask Moodle by their user id, without counting each course's participants")
    func request() async throws {
        let token = UUID().uuidString
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(Self.answer.utf8)), for: Self.endpoint(token: token))

        let courses = try await MoodleEnrolledCoursesService.courses(
            of: 43, token: token, session: Self.session(), siteURL: Self.site
        )

        let request = try #require(SettingsAPIStub.requests(for: Self.endpoint(token: token)).first)
        let body = SettingsAPIStub.bodyData(from: request).flatMap { String(data: $0, encoding: .utf8) }
        #expect(body == "wstoken=\(token)&userid=43&returnusercount=0")
        #expect(courses.map(\.id) == [30001, 900])
        #expect(courses.map(\.idnumber) == ["1141CS2001301", ""])
        #expect(courses.map(\.semester) == ["1141", ""])
    }
}

#if os(iOS)
@MainActor
@Suite(.serialized)
struct MoodleMemberCommonCoursesScreenTests {
    private static let member = MoodleMember(
        id: 43, fullName: "B11399002 @ Duck Tiger", idNumber: "B11399002", email: nil, groups: [], roles: [],
        pictureURL: nil, description: "", interests: [], fields: []
    )

    private static let longName = "Special Topics in Human-Computer Interaction and Ubiquitous Computing Systems"

    private static let terms = [
        MoodleCommonTerm(term: "1141", courses: [
            MoodleCommonCourse(id: 1, name: "Algorithms", details: ["CS2001301", "Wang"], courseNo: "CS2001301"),
            MoodleCommonCourse(id: 2, name: longName, details: ["CS5145701", "Professor Long Surname"], courseNo: "CS5145701"),
        ]),
        MoodleCommonTerm(term: "113H", courses: [
            MoodleCommonCourse(id: 3, name: "Swimming", details: ["PE1001301"], courseNo: "PE1001301"),
        ]),
        MoodleCommonTerm(term: "1132", courses: [
            MoodleCommonCourse(id: 4, name: "Introduction to Computers", details: ["CS1002301", "Chen"], courseNo: "CS1002301"),
        ]),
        MoodleCommonTerm(term: nil, courses: [
            MoodleCommonCourse(id: 900, name: "Department Notices", details: [], courseNo: nil),
        ]),
    ]

    private static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    private static func page(_ terms: [MoodleCommonTerm]) -> some View {
        ScrollView {
            MoodleMemberProfile(
                member: member, picture: nil, policy: VisualStylePolicy(preset: .default),
                writeTo: { _ in }, largePicture: { nil }, commonCourses: terms
            )
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.vertical, TigerDuckTheme.Spacing.xxl)
        }
        .background(Color.backgroundPrimary)
    }

    @Test("the member page lists the courses in common by term under headings, each row read whole and kept in the page",
          arguments: ClubScreensTests.looks)
    func section(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(Self.page(Self.terms), look: look, height: look.textSize == .large ? 812 : 2600)
            defer { window.isHidden = true }
            let title = String(localized: "course_member_common_courses")
            try await waitUntil { accessibilityElement(labeled: "Algorithms, CS2001301, Wang", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: "member-common-courses-\(look.testDescription)-\(Self.language)")

            let headings = ["114-1", "113-H", "113-2", String(localized: "course_member_common_courses_other")]
            #expect(accessibilityElement(labeled: title, in: window)?.accessibilityTraits.contains(.header) == true)
            var seen = Set<String>()
            #expect(exposedAccessibilityLabels(in: window).filter { headings.contains($0) && seen.insert($0).inserted } == headings)
            for heading in headings {
                #expect(accessibilityElement(labeled: heading, in: window)?.accessibilityTraits.contains(.header) == true, "\(heading)")
            }
            for label in [
                "Algorithms, CS2001301, Wang", "\(Self.longName), CS5145701, Professor Long Surname", "Swimming, PE1001301",
                "Introduction to Computers, CS1002301, Chen", "Department Notices",
            ] {
                let row = try #require(accessibilityElement(labeled: label, in: window), "\(label)")
                #expect(row.accessibilityTraits.contains(.button) == (label != "Department Notices"), "\(label)")
                #expect(row.accessibilityFrame.minX >= 0 && row.accessibilityFrame.maxX <= window.bounds.maxX + 0.5, "\(label)")
            }
        }
    }

    @Test("a course is looked up only for a sign-in that lasts until the answer")
    func lookUpEndsWithTheSignIn() async {
        let account = TestSignIn()
        var searches = 0
        func look(endsMeanwhile: Bool) async -> String? {
            await SchoolRefresh.listedCourse(semester: "1151", courseNo: "CS1", for: account.signIn) { semester, courseNos in
                searches += 1
                if endsMeanwhile { account.signOut() }
                return courseNos.map { SDCourse(courseNo: $0, courseName: $0, semester: semester) }
            }?.courseNo
        }
        #expect(await look(endsMeanwhile: false) == "CS1")
        #expect(await look(endsMeanwhile: true) == nil)
        #expect(await look(endsMeanwhile: false) == nil)
        #expect(searches == 2)
    }

    @Test("a member page with no courses in common has no such heading")
    func noSection() async throws {
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(Self.page([]), look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            try await waitUntil { accessibilityElement(labeled: "Duck Tiger", in: window) != nil }

            #expect(accessibilityElement(labeled: String(localized: "course_member_common_courses"), in: window) == nil)
        }
    }
}
#endif
