import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct LostCoursesTests {
    private static let resetDate = Date(timeIntervalSince1970: 1_788_249_600)

    /// The snapshot of an account whose courses the backend deleted as its last device stopped
    /// syncing them, after a reset of every term.
    private static let emptied: [String: Any] = [
        "courses": [[String: Any]](), "course_tombstones": [[String: Any]](), "term_resets": [String: Any](),
        "courses_reset_at": "2026-09-01T08:00:00+00:00", "courses_reset_hlc": 1,
    ]

    private static func course(_ courseNo: String, _ semester: String) -> SDCourse {
        SDCourse(courseNo: courseNo, courseName: courseNo, semester: semester)
    }

    /// Terms 1151, with a course added by hand and a deleted one, and 1142, with one added by hand.
    private static let held: [LostCourses.Term] = [
        ("1151", [course("CS1", "1151"), course("CS2", "1151")], [course("GE1", "1151")]),
        ("1142", [], [course("PE3", "1142")]), ("1141", [], []),
    ]

    private static func sendBack(
        _ terms: [LostCourses.Term], hides: [LostCourses.Hide] = [], after gate: FirstPullGate? = nil, on server: FakeCourseServer,
        madeAt: EditTime, while syncs: () -> Bool = { true },
        queueDelete: (LostCourses.Hide, Date) async -> Void = { _, _ in }, noteAdded: (String) -> Void = { _ in }
    ) async throws {
        let pulled = FirstPullGate()
        pulled.notePull(testSignIn)
        try await LostCourses.sendBack(
            (terms, hides), after: gate ?? pulled, on: server, madeAt: madeAt, for: testSignIn, while: syncs,
            queueDelete: queueDelete, noteAdded: noteAdded
        )
    }

    private static func missing(
        _ changes: [String: Any] = [:], lastSeenReset: Date? = resetDate
    ) -> (courses: [String], hides: [String]) {
        let missing = LostCourses.missing(
            from: emptied.merging(changes) { $1 }, held: held, hidden: ["1151:CS2", "1141:XX9"], lastSeenReset: lastSeenReset
        )
        return (
            missing.terms.flatMap { term in (term.fetched + term.userAdded).map { "\(term.semester):\($0.courseNo)" } },
            missing.hides.map { "\($0.semester):\($0.courseNo)" }
        )
    }

    @Test("a backend that deleted every course misses each shown course and each deletion held here, also after a reset of every term seen here before")
    func emptiedAccount() {
        for missing in [Self.missing(), Self.missing(["courses_reset_at": NSNull()], lastSeenReset: nil)] {
            #expect(missing.courses == ["1151:CS1", "1151:GE1", "1142:PE3"])
            #expect(missing.hides == ["1151:CS2", "1141:XX9"])
        }
    }

    @Test("a term the backend lists is left to the comparison, with the courses a pull hid here")
    func termTheBackendLists() {
        let missing = Self.missing(["courses": [["semester": "1151", "course_no": "CS1"]]])
        #expect(missing.courses == ["1142:PE3"])
        #expect(missing.hides == ["1141:XX9"])
    }

    @Test("a term the backend holds only deletions of is still missing, without the course another device deleted")
    func termWithDeletions() {
        let own = Self.missing(["course_tombstones": [["semester": "1151", "course_no": "CS2"]]])
        #expect(own.courses == ["1151:CS1", "1151:GE1", "1142:PE3"])
        #expect(own.hides == ["1141:XX9"])
        let another = Self.missing(["course_tombstones": [
            ["semester": "1151", "course_no": "CS1"], ["semester": "1142", "course_no": "PE3"],
        ]])
        #expect(another.courses == ["1151:GE1"])
        #expect(another.hides == ["1151:CS2", "1141:XX9"])
    }

    @Test("a term that was reset is not missing, and neither is any after a reset of every term not seen here, or in a snapshot without courses")
    func resetTerms() {
        let termReset = Self.missing(["term_resets": ["1151": 2]])
        #expect(termReset.courses == ["1142:PE3"])
        #expect(termReset.hides == ["1141:XX9"])
        for missing in [Self.missing(lastSeenReset: Self.resetDate.addingTimeInterval(-1)), Self.missing(["courses": NSNull()])] {
            #expect(missing.courses.isEmpty)
            #expect(missing.hides.isEmpty)
        }
    }

    @Test("each term goes back in one upload that names its hand-added courses, resets nothing, and stops once course sync goes off")
    func sendsTheTermsBack() async throws {
        let server = FakeCourseServer(rows: [])
        let merged = SDCourse(courseNo: "MG4", courseName: "MG4", moodleIdNumber: "1151MG4", semester: "1151")
        let terms: [LostCourses.Term] = [
            ("1151", [Self.course("CS1", "1151")], [Self.course("GE1", "1151"), merged]), ("1142", [], [Self.course("PE3", "1142")]),
            ("1141", [Self.course("MA4", "1141")], []),
        ]
        var landed: Set<String> = []
        let readAt = EditTime.now()

        try await Self.sendBack(
            terms, on: server, madeAt: readAt, while: { server.uploads.count < 2 }, noteAdded: { landed.insert($0) }
        )

        #expect(server.uploads.map { $0.request.courses.map(\.courseNo) } == [["CS1", "GE1", "MG4"], ["PE3"]])
        #expect(server.uploads.map { $0.request.handAddedCourses?.map(\.courseKey) } == [["client:1151:GE1"], ["client:1142:PE3"]])
        #expect(server.uploads.map(\.addedAt) == [readAt, readAt])
        #expect(server.resets.isEmpty)
        #expect(landed == ["1151:GE1", "1151:MG4", "1142:PE3"])
    }

    @Test("nothing goes back before the sign-in's first pull, and a deletion is as old as the snapshot it was missing from")
    func waitsForTheFirstPull() async throws {
        let server = FakeCourseServer(rows: [])
        let gate = FirstPullGate()
        let readAt = EditTime.stamped(Date(timeIntervalSinceNow: -60))
        var deleted: [(key: String, stamp: Date)] = []
        let run = Task {
            try await Self.sendBack(
                [("1151", [Self.course("CS1", "1151")], [])], hides: [("1151", "CS2")], after: gate, on: server, madeAt: readAt,
                queueDelete: { deleted.append(("\($0.semester):\($0.courseNo)", $1)) }
            )
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(server.uploads.isEmpty && deleted.isEmpty)

        gate.notePull(testSignIn)
        try await run.value

        #expect(server.uploads.map { $0.request.courses.map(\.courseNo) } == [["CS1"]])
        #expect(deleted.map(\.key) == ["1151:CS2"])
        #expect(deleted.map(\.stamp) == [readAt.wall])
    }

    @Test("a sign-out while it waits for the first pull sends nothing back")
    func signOutBeforeTheFirstPull() async {
        let server = FakeCourseServer(rows: [])
        let gate = FirstPullGate()
        let run = Task {
            try await Self.sendBack([("1151", [Self.course("CS1", "1151")], [])], after: gate, on: server, madeAt: .now())
        }
        for _ in 0..<20 { await Task.yield() }
        gate.signedOut()
        await #expect(throws: FullSyncAbandoned.self) { try await run.value }
        #expect(server.uploads.isEmpty)
    }

    @Test("the pull after it keeps the hand-added course, which a pull of the emptied account drops")
    func thePullAfterKeepsTheHandAdd() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "LostCoursesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let courses = CourseStore(folders: CacheFolders(root: root))
        courses.saveCourses([Self.course("CS1", "1151")], semester: "1151", for: testSignIn)
        let server = FakeCourseServer(rows: [])
        @MainActor func dropped() -> Set<String> {
            let rows: [[String: Any]] = server.rows.compactMap { $0.split(separator: ":").last }
                .map { ["semester": "1151", "course_no": String($0)] }
            return CourseRosterReconciler.readTerm(
                "1151", rows: rows, tombstones: [], selectionDropped: [], userAdded: [Self.course("GE1", "1151")], hidden: [], adding: [],
                termWasReset: CourseOverridesReconciler.coveringReset(Self.emptied, semester: "1151") != nil,
                liveAnswer: nil, courses: courses
            ).unlisted.drop
        }
        #expect(dropped() == ["GE1"])
        let readAt = EditTime.now()

        try await Self.sendBack([("1151", [Self.course("CS1", "1151")], [Self.course("GE1", "1151")])], on: server, madeAt: readAt)

        #expect(dropped().isEmpty)
    }

    @Test("an upload that fails throws, so the check runs again, and notes no course as back")
    func failedUpload() async {
        let server = FakeCourseServer(rows: [])
        server.failingUploads = 1
        var landed: [String] = []
        let readAt = EditTime.now()

        await #expect(throws: URLError.self) {
            try await Self.sendBack(
                [("1151", [], [Self.course("GE1", "1151")])], on: server, madeAt: readAt, noteAdded: { landed.append($0) }
            )
        }

        #expect(landed.isEmpty)
        #expect(server.rows.isEmpty)
    }
}
