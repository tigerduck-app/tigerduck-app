import SwiftUI
import os

final class ColorState: @unchecked Sendable {
    /// nil until the map file is read. Behind the lock screen the file exists but cannot be opened
    /// (`completeFileProtectionUnlessOpen`), and an empty map then would hand out fresh colours and
    /// save them over the file's.
    private nonisolated(unsafe) var map: [String: UInt32]?
    private nonisolated(unsafe) var unreadableReads = 0
    private nonisolated(unsafe) var lastCountedRead: Date?
    private let lock = OSAllocatedUnfairLock()
    private let io: IO

    private nonisolated struct IO {
        let load: @Sendable () -> [String: UInt32]?
        let save: @Sendable ([String: UInt32]) -> Void
        let notePick: @Sendable (String) -> Void
        let forgetPicks: @Sendable ([String]) -> Void
        let protectedDataAvailable: @Sendable () -> Bool
        let now: @Sendable () -> Date
    }

    nonisolated static let unreadableReadLimit = 3
    nonisolated static let unreadableReadSpacing: TimeInterval = 10

    nonisolated(unsafe) private(set) var saves = 0

    init(
        load: @escaping @Sendable () -> [String: UInt32]?,
        save: @escaping @Sendable ([String: UInt32]) -> Void,
        notePick: @escaping @Sendable (String) -> Void,
        forgetPicks: @escaping @Sendable ([String]) -> Void,
        protectedDataAvailable: @escaping @Sendable () -> Bool = ColorState.isProtectedDataAvailable,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        io = IO(load: load, save: save, notePick: notePick, forgetPicks: forgetPicks,
                protectedDataAvailable: protectedDataAvailable, now: now)
        self.map = read()
    }

    /// Every colour read runs on the main actor, where `UIApplication` answers. A read from
    /// anywhere else answers false, which counts nothing toward giving up on the file.
    nonisolated static func isProtectedDataAvailable() -> Bool {
        #if os(iOS)
        guard Thread.isMainThread else { return false }
        return MainActor.assumeIsolated { UIApplication.shared.isProtectedDataAvailable }
        #else
        return true
        #endif
    }

    private func loadedMap() -> [String: UInt32]? {
        if map == nil { map = read() }
        return map
    }

    private nonisolated func read() -> [String: UInt32]? {
        if let stored = io.load() {
            unreadableReads = 0
            return stored
        }
        guard io.protectedDataAvailable() else { return nil }
        let now = io.now()
        if lastCountedRead.map({ now.timeIntervalSince($0) >= Self.unreadableReadSpacing }) ?? true {
            lastCountedRead = now
            unreadableReads += 1
            if unreadableReads == Self.unreadableReadLimit {
                AppLogger.persistence.error("Course colour map unreadable with protected data available, starting from an empty map")
            }
        }
        return unreadableReads >= Self.unreadableReadLimit ? [:] : nil
    }

    func snapshot() -> [String: UInt32] {
        lock.withLock { loadedMap() ?? [:] }
    }

    func hex(for courseNo: String, palette: [UInt32]) -> UInt32 {
        lock.withLock {
            loadedMap()?[courseNo] ?? Self.unassignedHex(for: courseNo, palette: palette)
        }
    }

    func ensureAssignments(courseNos: [String], moodleColors: [String: UInt32] = [:], palette: [UInt32]) {
        let didMutate: Bool = lock.withLock {
            guard var map = loadedMap() else { return false }
            var mutated = false
            var seenHexes: Set<UInt32> = []
            for courseNo in map.keys.sorted() {
                guard let hex = map[courseNo], !Self.mayBeShared(hex) else { continue }
                if seenHexes.insert(hex).inserted { continue }
                map.removeValue(forKey: courseNo)
                mutated = true
            }
            var used = Set(map.values)
            for courseNo in courseNos.sorted() where map[courseNo] == nil {
                let assigned = moodleColors[courseNo]
                    ?? Self.pickUnusedHex(seed: courseNo, used: used, beside: courseNos.compactMap { map[$0] }, palette: palette)
                map[courseNo] = assigned
                used.insert(assigned)
                mutated = true
            }
            self.map = map
            return mutated
        }
        if didMutate { persist() }
    }

    func setColor(hex newHex: UInt32, for courseNo: String, palette: [UInt32]) -> [String: UInt32] {
        let changed: [String: UInt32] = lock.withLock {
            guard let map = loadedMap() else { return [:] }
            let result = Self.assigning(newHex, to: courseNo, in: map, palette: palette, isSame: Self.looksLike)
            self.map = result.map
            return result.changed
        }
        if !changed.isEmpty {
            persist()
            io.notePick(courseNo)
        }
        return changed
    }

    func applyColors(_ colors: [(courseNo: String, hex: UInt32)], palette: [UInt32]) -> Bool {
        let didMutate: Bool = lock.withLock {
            guard let current = loadedMap() else { return false }
            var updated = current
            for (courseNo, hex) in colors {
                updated = Self.assigning(hex & 0xFFFFFF, to: courseNo, in: updated, palette: palette).map
            }
            guard updated != current else { return false }
            map = updated
            return true
        }
        if didMutate { persist() }
        return didMutate
    }

    func takeMoodleColors(_ colors: [String: UInt32]) {
        let didMutate: Bool = lock.withLock {
            guard let current = loadedMap() else { return false }
            let moving = colors.filter { courseNo, hex in current[courseNo].map { $0 != hex } == true }
            map = current.merging(moving) { $1 }
            return !moving.isEmpty
        }
        if didMutate { persist() }
    }

    /// Moodle gives two courses one colour when their ids end alike, so its colours stay shared.
    private nonisolated static func mayBeShared(_ hex: UInt32) -> Bool {
        TigerDuckTheme.moodleCourseColors.contains(hex)
    }

    nonisolated static func assigning(
        _ newHex: UInt32,
        to courseNo: String,
        in map: [String: UInt32],
        palette: [UInt32],
        isSame: (UInt32, UInt32) -> Bool = (==)
    ) -> (map: [String: UInt32], changed: [String: UInt32]) {
        if let current = map[courseNo], isSame(current, newHex) { return (map, [:]) }
        var updated = map
        let displaced = map.compactMap { entry -> String? in
            entry.key != courseNo && isSame(entry.value, newHex) && !mayBeShared(entry.value) ? entry.key : nil
        }.sorted()
        updated[courseNo] = newHex
        for d in displaced { updated.removeValue(forKey: d) }
        var used = Set(updated.values)
        for d in displaced {
            let assigned = pickUnusedHex(seed: d, used: used, beside: [newHex], palette: palette)
            updated[d] = assigned
            used.insert(assigned)
        }
        return (updated, updated.filter { map[$0.key] != $0.value })
    }

    func reload() {
        lock.withLock { map = read() }
    }

    @discardableResult
    func reassignAll(courseNos: [String], moodleColors: [String: UInt32] = [:], palette: [UInt32]) -> Bool {
        let reassigned: Bool = lock.withLock {
            guard let current = loadedMap() else { return false }
            let shuffled = palette.shuffled()
            var fresh = current.filter { !courseNos.contains($0.key) }
            var used = Set(fresh.values)
            for courseNo in courseNos.sorted() {
                let assigned = moodleColors[courseNo]
                    ?? Self.pickUnusedHex(seed: courseNo, used: used, beside: courseNos.compactMap { fresh[$0] }, palette: shuffled)
                fresh[courseNo] = assigned
                used.insert(assigned)
            }
            map = fresh
            return true
        }
        guard reassigned else { return false }
        persist()
        io.forgetPicks(courseNos)
        return true
    }

    private func persist() {
        guard let snapshot = lock.withLock({ map }) else { return }
        io.save(snapshot)
        lock.withLock {
            unreadableReads = 0
            saves &+= 1
        }
    }

    /// Flipping these bits of a colour's blue does not show.
    private static let unseenBits: UInt32 = 0b111

    nonisolated static func looksLike(_ hex: UInt32, _ other: UInt32) -> Bool {
        hex | unseenBits == other | unseenBits
    }

    private nonisolated static func pickUnusedHex(
        seed: String, used: Set<UInt32>, beside shown: [UInt32], palette: [UInt32]
    ) -> UInt32 {
        let start = hashIndex(for: seed, paletteCount: palette.count)
        let candidates = (palette[start...] + palette[..<start])
            .filter { color in !shown.contains { looksLike($0, color) } }
        if let unused = candidates.first(where: { !used.contains($0) }) { return unused }
        for color in candidates {
            if let unused = (1...unseenBits).lazy.map({ color ^ $0 }).first(where: { !used.contains($0) }) { return unused }
        }
        var state = TigerDuckTheme.fnv1a(seed)
        for _ in 0..<256 {
            state = state &* 1_664_525 &+ 1_013_904_223
            let candidate = state >> 8
            if !used.contains(candidate) { return candidate }
        }
        return palette[start] ^ UInt32(truncatingIfNeeded: used.count)
    }

    nonisolated static func unassignedHex(for courseNo: String, palette: [UInt32]) -> UInt32 {
        palette[hashIndex(for: courseNo, paletteCount: palette.count)]
    }

    nonisolated static func hex(of courseNo: String, in map: [String: UInt32]) -> UInt32 {
        map[courseNo] ?? unassignedHex(for: courseNo, palette: TigerDuckTheme.coursePaletteHexes)
    }

    private nonisolated static func hashIndex(for courseNo: String, paletteCount: Int) -> Int {
        var h = 0
        for c in courseNo.unicodeScalars {
            h = (h &* 31 &+ Int(c.value)) & 0x7FFFFFFF
        }
        return h % paletteCount
    }
}
