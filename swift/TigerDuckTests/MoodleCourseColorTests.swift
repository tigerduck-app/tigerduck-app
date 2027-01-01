import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct MoodleCourseColorTests {
    @MainActor
    private final class Folder {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MoodleCourseColorTests-\(UUID().uuidString)", isDirectory: true)
        lazy var files = CourseColorFiles(folders: CacheFolders(root: root))
        lazy var store = CourseColorStore(files: files)

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    private static let palette = TigerDuckTheme.coursePaletteHexes
    private static let moodle = TigerDuckTheme.moodleCourseColors
    private static let ids = ["1151CS1": 4127, "1151CS2": 5337, "1151CS3": 902]

    private static func course(_ courseNo: String, moodle: Bool = true) -> SDCourse {
        SDCourse(courseNo: courseNo, courseName: courseNo, moodleIdNumber: moodle ? "1151\(courseNo)" : nil, semester: "1151")
    }

    @Test("Moodle's ten course colours come out readable on both cards, picked by the id's last digit")
    func theTenColoursAreMoodlesMadeReadable() {
        #expect(Self.moodle == [
            0x569E9E, 0x5E96CF, 0x8F88E0, 0x8F9395, 0x00A685, 0x0984E3, 0x8B9498, 0xAF8C4C, 0xE16C96, 0x6C5CE7,
        ])
        #expect(TigerDuckTheme.moodleCourseColor(forCourseId: 4127) == 0xAF8C4C)
        #expect(TigerDuckTheme.moodleCourseColor(forCourseId: 90) == 0x569E9E)
    }

    @Test("A new course with a Moodle id gets the colour Moodle draws it in")
    func aNewCourseWithAMoodleIdGetsItsMoodleColour() {
        let folder = Folder()

        folder.store.ensureAssignments(courses: [Self.course("CS1")], ids: { Self.ids }, for: testSignIn)

        #expect(folder.store.map == ["CS1": Self.moodle[7]])
    }

    @Test("A course Moodle does not list gets one of Moodle's ten by its number, the same on the device that added it and one it synced to")
    func aCourseMoodleDoesNotList() {
        let here = Folder()
        let synced = Folder()
        let courseNos = ["CS5", "CS6", "CS7"]
        let byNumber = Dictionary(uniqueKeysWithValues: courseNos.map { ($0, TigerDuckTheme.moodleCourseColor(forCourseNo: $0)) })

        here.store.ensureAssignments(courses: courseNos.map { Self.course($0, moodle: false) }, ids: { Self.ids }, for: testSignIn)
        synced.store.ensureAssignments(courses: courseNos.map { Self.course($0) }, ids: { Self.ids }, for: testSignIn)

        #expect(here.store.map == byNumber && synced.store.map == byNumber)
        #expect(byNumber.values.allSatisfy(Self.moodle.contains))
    }

    @Test("Reassigning every colour replaces a pick with Moodle's colour, and a course Moodle does not list gets its own back")
    func aResetReplacesAPick() {
        let folder = Folder()
        let courses = [Self.course("CS1"), Self.course("CS3"), Self.course("CS5", moodle: false)]
        folder.store.ensureAssignments(courses: courses, ids: { [:] }, for: testSignIn)
        folder.store.pick(0x123456, courseNo: "CS1", palette: Self.palette, for: testSignIn)

        folder.store.reassignAll(courses: courses, ids: Self.ids, for: testSignIn)

        #expect(folder.store.map["CS1"] == Self.moodle[7])
        #expect(folder.store.map["CS3"] == Self.moodle[2])
        #expect(folder.store.map["CS5"] == TigerDuckTheme.moodleCourseColor(forCourseNo: "CS5"))
        #expect(folder.files.loadPickedCourseColors().isEmpty)
    }

    @Test("A reset sends every course, its colour changed or not, and no course it did not reset")
    func aResetSendsEveryCourse() {
        let courses = [Self.course("CS1"), Self.course("CS5", moodle: false)]
        let colors: [String: UInt32] = ["CS1": Self.moodle[7], "CS5": 0xFF6B6B, "CS9": 0x4ECDC4]

        let sent = EditSender.resetColorOverrides(courses, colors: colors, semester: "1151")

        #expect(sent.map(\.moodleId) == ["1151CS1", "1151CS5"])
        #expect(sent.map(\.colorHex) == ["#AF8C4C", "#FF6B6B"])
    }

    @Test("Two courses whose Moodle ids end alike share Moodle's colour, here and from the server")
    func twoCoursesMayShareTheirMoodleColour() {
        let folder = Folder()
        let courses = [Self.course("CS1"), Self.course("CS2")]

        folder.store.ensureAssignments(courses: courses, ids: { Self.ids }, for: testSignIn)
        folder.store.ensureAssignments(courses: courses, ids: { Self.ids }, for: testSignIn)
        folder.store.applyColors([("CS9", Self.moodle[7])], palette: Self.palette, for: testSignIn)
        #expect(folder.store.map == ["CS1": Self.moodle[7], "CS2": Self.moodle[7], "CS9": Self.moodle[7]])
        folder.store.reassignAll(courses: courses, ids: Self.ids, for: testSignIn)

        #expect(folder.store.map == ["CS1": Self.moodle[7], "CS2": Self.moodle[7], "CS9": Self.moodle[7]])
        let pulled = Folder()
        pulled.store.applyColors([("CS1", Self.moodle[7]), ("CS2", Self.moodle[7])], palette: Self.palette, for: testSignIn)
        #expect(pulled.store.map == ["CS1": Self.moodle[7], "CS2": Self.moodle[7]])
    }

    @Test("Moodle colours for a sign-in that has ended are not kept")
    func aWriteAfterTheSignInEndedIsDropped() {
        let folder = Folder()
        let courses = [Self.course("CS1")]

        folder.store.ensureAssignments(courses: courses, ids: { Self.ids }, for: endedTestSignIn)
        folder.store.reassignAll(courses: courses, ids: Self.ids, for: endedTestSignIn)

        #expect(folder.store.map.isEmpty)
    }
}
