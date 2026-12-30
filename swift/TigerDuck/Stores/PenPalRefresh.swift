import Defaults
import Foundation
import os

/// Reads the pen pal list, and what each pen pal shares, into the class table list while
/// TigerSync is on on this device. One run goes at a time; a call during a run gets one more run
/// after it, which reads the list again.
@MainActor
@Observable
final class PenPalRefresh: AccountScoped {
    typealias Shared = ImportedPerson.PenPal.Shared

    static let shared = PenPalRefresh()

    nonisolated struct Assignments: Equatable, Sendable {
        typealias Element = PenPalAPI.Assignment

        let version: String
        let items: [Element]
    }

    /// Each pen pal's assignments by pairing, held only while the app runs: they carry another
    /// student's descriptions, and are read again after a launch.
    private(set) var assignments: [UUID: Assignments] = [:]

    @ObservationIgnored private let list: ImportedClassTableStore
    @ObservationIgnored private let preferences: PenPalPreferences
    @ObservationIgnored private let client: PenPalClient
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored let courses: PenPalCourseLookups
    @ObservationIgnored private let gate = FullSyncGate()
    @ObservationIgnored private var asked: SignIn?
    // shortcut: held in memory, so quitting before a read lists the pen pal loses the nickname; store it if that is reported.
    @ObservationIgnored private var nicknames: [UUID: String] = [:]

    init(
        list: ImportedClassTableStore = .shared, preferences: PenPalPreferences = .shared,
        client: PenPalClient = PenPalClient(), now: @escaping () -> Date = { Date() },
        currentTerm: @escaping () -> String = { SchoolTerms.current },
        lookUpTerm: @escaping PenPalCourseLookups.TermLookup = PenPalCourseLookups.atSchool
    ) {
        self.list = list
        self.preferences = preferences
        self.client = client
        self.now = now
        courses = PenPalCourseLookups(list: list, currentTerm: currentTerm, lookUpTerm: lookUpTerm)
    }

    func show(_ items: [PenPalAPI.Assignment], of id: UUID) {
        assignments[id] = Assignments(version: "", items: items)
    }

    /// A nickname for a pen pal just paired, whom the list may not hold yet; the read that
    /// lists them gives it.
    func name(_ id: UUID, _ nickname: String, for signIn: SignIn) async {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard signIn.isCurrent, !name.isEmpty, list.rename(id, to: name, for: signIn) == .skipped else { return }
        nicknames[id] = name
        await refresh(for: signIn)
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.assignments = [:]
        shared.nicknames = [:]
        shared.courses.forget()
    }

    func refresh(for signIn: SignIn) async {
        guard mayRead(for: signIn), !signIn.isDemo else { return }
        asked = signIn
        _ = await gate.run(followUp: true, mayFollow: { Defaults[.cloudSyncEnabled] }) { [weak self] in
            await self?.run()
            return .synced
        }
    }

    private func mayRead(for signIn: SignIn) -> Bool {
        signIn.isCurrent && Defaults[.cloudSyncEnabled]
    }

    private func run() async {
        guard let signIn = asked, mayRead(for: signIn) else { return }
        do {
            if let read = try await client.list(etag: list.penPalsETag, for: signIn) {
                guard take(read.list, etag: read.etag, for: signIn) else { return }
            }
        } catch {
            AppLogger.sync.error("pen pal list failed: \(error.localizedDescription, privacy: .private)")
            return
        }
        for id in list.people.filter({ $0.penPal != nil }).map(\.id) {
            for shared in Shared.allCases { await read(shared, of: id, for: signIn) }
        }
        courses.lookUpCurrentTerm(for: signIn) { [weak self] in self?.mayRead(for: signIn) == true }
    }

    private func take(_ answer: PenPalAPI.List, etag: String?, for signIn: SignIn) -> Bool {
        guard mayRead(for: signIn) else { return false }
        let listed = Set(answer.penPals.map(\.id))
        var people = list.people.filter { $0.penPal == nil || listed.contains($0.id) }
        var replaced: [UUID: UUID] = [:]
        for penPal in answer.penPals {
            if let index = people.firstIndex(where: { $0.id == penPal.id }) {
                people[index].penPal?.take(penPal)
                people[index].dropUnsharedClassTable()
            } else if let index = people.firstIndex(where: { $0.penPal == nil && $0.studentId == penPal.studentId }) {
                let copy = people[index]
                replaced[copy.id] = penPal.id
                people[index] = ImportedPerson(
                    id: penPal.id, studentId: penPal.studentId, nickname: copy.nickname, importedAt: copy.importedAt,
                    sharedAt: copy.sharedAt, terms: copy.terms, placement: copy.placement, penPal: ImportedPerson.PenPal(penPal),
                    importID: copy.id
                )
            } else {
                var person = ImportedPerson(
                    id: penPal.id, studentId: penPal.studentId, nickname: "", importedAt: now(), sharedAt: nil, terms: [],
                    penPal: ImportedPerson.PenPal(penPal)
                )
                person.nickname = person.defaultNickname
                people.append(person)
            }
        }
        if !replaced.isEmpty { preferences.keepImports(Array(replaced.values), in: people, for: signIn) }
        people = preferences.stored.applied(to: people)
        let shown = list.shownPersonID
        guard list.update(for: signIn, penPalsETag: .some(etag), { $0 = people }) == .saved else { return false }
        if let shown, let pairing = replaced[shown] { list.show(pairing) }
        for (id, name) in nicknames where listed.contains(id) {
            list.rename(id, to: name, for: signIn)
            nicknames[id] = nil
        }
        let kept = assignments.filter { record($0.key)?.mayRead(.assignments) == true }
        if kept.count != assignments.count { assignments = kept }
        return true
    }

    private func record(_ id: UUID) -> ImportedPerson.PenPal? {
        list.people.first { $0.id == id }?.penPal
    }

    private func applied(_ shared: Shared, of id: UUID) -> String? {
        switch shared {
        case .classTable: record(id)?.applied.classTable
        case .clubs: record(id)?.applied.clubs
        case .assignments: assignments[id]?.version
        }
    }

    private func listed(_ shared: Shared, of id: UUID) -> String? {
        switch shared {
        case .classTable: record(id)?.listed?.classTable
        case .clubs: record(id)?.listed?.clubs
        case .assignments: record(id)?.listed?.assignments
        }
    }

    private func read(_ shared: Shared, of id: UUID, for signIn: SignIn) async {
        guard mayRead(for: signIn), record(id)?.mayRead(shared) == true, listed(shared, of: id) != applied(shared, of: id) else { return }
        do {
            switch shared {
            case .classTable:
                let answer = try await client.classTable(of: id, for: signIn)
                change(id, reading: shared, for: signIn) { $0.takeClassTable(answer, at: now()) }
            case .clubs:
                let answer = try await client.clubs(of: id, for: signIn)
                change(id, reading: shared, for: signIn) {
                    $0.penPal?.clubs = answer.clubs
                    $0.penPal?.applied.clubs = answer.version
                }
            case .assignments:
                let answer = try await client.assignments(of: id, for: signIn)
                guard mayRead(for: signIn), record(id)?.mayRead(shared) == true else { return }
                assignments[id] = Assignments(version: answer.version, items: answer.assignments)
            }
        } catch is PenPalAPI.Refusal {
            refused(shared, of: id, for: signIn)
        } catch {
            AppLogger.sync.error("pen pal read failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func change(_ id: UUID, reading shared: Shared, for signIn: SignIn, _ edit: (inout ImportedPerson) -> Void) {
        guard mayRead(for: signIn), record(id)?.mayRead(shared) == true else { return }
        list.update(for: signIn) { people in
            guard let index = people.firstIndex(where: { $0.id == id }) else { return }
            edit(&people[index])
        }
    }

    private func refused(_ shared: Shared, of id: UUID, for signIn: SignIn) {
        guard mayRead(for: signIn) else { return }
        switch shared {
        case .classTable:
            break
        case .clubs:
            guard let penPal = record(id), penPal.applied.clubs != nil || !penPal.clubs.isEmpty else { return }
            list.update(for: signIn) { people in
                guard let index = people.firstIndex(where: { $0.id == id }) else { return }
                people[index].penPal?.dropClubs()
            }
        case .assignments:
            assignments[id] = nil
        }
    }
}

private extension ImportedPerson {
    mutating func takeClassTable(_ answer: PenPalAPI.ClassTable, at time: Date) {
        terms = answer.terms.map { term in
            let courseNos = term.courses.map(\.courseNo)
            let held = terms.first { $0.semester == term.semester }?.courses ?? []
            return Term(semester: term.semester, courseNos: courseNos, courses: held.filter { courseNos.contains($0.courseNo) })
        }
        var colors: [String: [String: String]] = [:]
        for term in answer.terms {
            for course in term.courses { colors[term.semester, default: [:]][course.courseNo] = course.color }
        }
        penPal?.colors = colors
        penPal?.applied.classTable = answer.version
        importedAt = time
    }
}

extension PenPalRefresh.Assignments {
    func unfinished(courseNo: String, semester: String) -> [PenPalAPI.Assignment] {
        items.filter { !$0.done && $0.courseNo == courseNo && $0.semester == semester }
    }
}
