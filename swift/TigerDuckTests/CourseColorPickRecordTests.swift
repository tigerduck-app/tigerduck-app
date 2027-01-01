import Foundation
import Testing
@testable import TigerDuck

struct CourseColorPickRecordTests {
    private final class Store: @unchecked Sendable {
        private let lock = NSLock()
        private var map: [String: UInt32]
        private var picks: Set<String> = []

        init(map: [String: UInt32]) { self.map = map }

        func read() -> [String: UInt32]? { lock.withLock { map } }
        func write(_ next: [String: UInt32]) { lock.withLock { map = next } }
        func notePick(_ courseNo: String) { lock.withLock { _ = picks.insert(courseNo) } }
        func forgetPicks(_ courseNos: [String]) { lock.withLock { picks.subtract(courseNos) } }
        var picked: Set<String> { lock.withLock { picks } }
    }

    private static let palette = TigerDuckTheme.coursePaletteHexes

    private static func makeState(_ store: Store) -> ColorState {
        ColorState(
            load: { store.read() }, save: { store.write($0) },
            notePick: { store.notePick($0) }, forgetPicks: { store.forgetPicks($0) },
            protectedDataAvailable: { true }
        )
    }

    private static func folders(at root: URL) -> CacheFolders {
        CacheFolders(
            cache: root.appendingPathComponent("cache", isDirectory: true),
            persistent: root.appendingPathComponent("persistent", isDirectory: true)
        )
    }

    private static func makeColors(at root: URL) -> CourseColorFiles {
        CourseColorFiles(folders: folders(at: root))
    }

    @Test("a pick is noted for its course, not for the course it moves off that colour")
    func aPickIsNotedForItsCourseOnly() throws {
        let store = Store(map: [:])
        let state = Self.makeState(store)
        state.ensureAssignments(courseNos: ["CS1010001", "CS1010002"], palette: Self.palette)
        let taken = try #require(store.read()?["CS1010002"])

        let changed = state.setColor(hex: taken, for: "CS1010001", palette: Self.palette)

        #expect(Set(changed.keys) == ["CS1010001", "CS1010002"])
        #expect(store.picked == ["CS1010001"])
    }

    @Test("generated colours, the server's and a pick of the colour a course has already are no picks")
    func onlyAPickThatChangesAColourIsNoted() {
        let store = Store(map: [:])
        let state = Self.makeState(store)
        state.ensureAssignments(courseNos: ["CS1010001"], palette: Self.palette)
        _ = state.applyColors([("CS1010002", 0x123456)], palette: Self.palette)

        _ = state.setColor(hex: state.hex(for: "CS1010001", palette: Self.palette), for: "CS1010001", palette: Self.palette)

        #expect(store.picked.isEmpty)
    }

    @Test("reassigning colours forgets the picks of those courses and keeps every other term's colours and picks")
    func reassigningForgetsThePicks() {
        let taken = Self.palette[0]
        let store = Store(map: ["CS1010001": 0x123456, "CS0990001": 0x123457, "CS0990002": taken])
        let state = Self.makeState(store)
        _ = state.setColor(hex: 0x654321, for: "CS1010001", palette: Self.palette)
        _ = state.setColor(hex: 0x654322, for: "CS0990001", palette: Self.palette)
        #expect(store.picked == ["CS1010001", "CS0990001"])

        let current = (1...Self.palette.count - 1).map { "CS101\(1000 + $0)" }
        state.reassignAll(courseNos: ["CS1010001"] + current.dropLast(), palette: Self.palette)

        #expect(store.picked == ["CS0990001"])
        let map = state.snapshot()
        #expect(map["CS0990001"] == 0x654322 && map["CS0990002"] == taken)
        #expect(map["CS1010001"].map(Self.palette.contains) == true)
        #expect(Set(map.values).count == map.count, "no course takes a colour another term's holds")
    }

    @Test("with every palette colour held by other terms, a reset still gives a term colours that look like the palette's")
    func resetWithATakenPalette() {
        let others = Dictionary(uniqueKeysWithValues: Self.palette.enumerated().map { ("CS09\(1000 + $0)", $1) })
        let store = Store(map: others)
        let state = Self.makeState(store)
        let current = (0..<8).map { "CS10\(1000 + $0)" }
        let looks = Set(Self.palette.map { $0 | 0b111 })

        for _ in 0..<3 { state.reassignAll(courseNos: current, palette: Self.palette) }
        let map = state.snapshot()
        let given = current.compactMap { map[$0] }

        #expect(Set(given.map { $0 | 0b111 }).count == current.count && looks.isSuperset(of: given.map { $0 | 0b111 }))
        #expect(Set(map.values).count == map.count)
        #expect(map.filter { others[$0.key] != nil } == others)
        state.ensureAssignments(courseNos: current + others.keys, palette: Self.palette)
        #expect(state.snapshot() == map)
        _ = state.applyColors(map.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }, palette: Self.palette)
        #expect(state.snapshot() == map, "the colours another device sends stay as they are")
    }

    @Test("a pick moves whatever looks like it to another of the palette's colours, however many terms hold them all")
    func pickWithATakenPalette() throws {
        let others = Dictionary(uniqueKeysWithValues: Self.palette.enumerated().map { ("CS09\(1000 + $0)", $1) })
        let picked = Self.palette[3]
        let state = Self.makeState(Store(map: others.merging(["CS1001": picked ^ 1, "CS1002": 0x123456]) { $1 }))

        #expect(state.setColor(hex: picked, for: "CS1001", palette: Self.palette).isEmpty)
        let changed = state.setColor(hex: picked, for: "CS1002", palette: Self.palette)

        #expect(Set(changed.keys) == ["CS1001", "CS1002", "CS091003"] && changed["CS1002"] == picked)
        for (courseNo, hex) in changed where courseNo != "CS1002" {
            #expect(!ColorState.looksLike(hex, picked) && Self.palette.contains { ColorState.looksLike($0, hex) })
        }
        let map = state.snapshot()
        #expect(Set(map.values).count == map.count)

        let beside = state.setColor(hex: map["CS1001", default: 0] ^ 1, for: "CS1002", palette: Self.palette)
        #expect(!ColorState.looksLike(beside["CS1001", default: 0], beside["CS1002", default: 0]))
    }

    @Test("the picks outlive a relaunch and go with the account's colours at a sign-out")
    @MainActor
    func thePicksFollowTheAccount() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CourseColorPickRecordTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        Self.makeColors(at: root).notePickedCourseColor("CS1010001")
        Self.makeColors(at: root).notePickedCourseColor("CS1010002")
        #expect(Self.makeColors(at: root).loadPickedCourseColors() == ["CS1010001", "CS1010002"])

        await withExclusiveRealDefaults { TestCache(folders: Self.folders(at: root)).forgetAccount() }

        #expect(Self.makeColors(at: root).loadPickedCourseColors().isEmpty)
    }

    @Test("a colour map emptied here leaves no picks")
    func anEmptiedMapLeavesNoPicks() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CourseColorPickRecordTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let colors = Self.makeColors(at: root)
        colors.saveCourseColorMap(["CS1010001": 0x123456])
        colors.notePickedCourseColor("CS1010001")

        colors.saveCourseColorMap(["CS1010001": 0x654321])
        #expect(colors.loadPickedCourseColors() == ["CS1010001"])
        colors.saveCourseColorMap([:])

        #expect(colors.loadPickedCourseColors().isEmpty)
    }
}
