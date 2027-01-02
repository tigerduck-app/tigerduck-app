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
    @ObservationIgnored private let listRead: @MainActor ([ImportedPerson], [UUID]?, SignIn) async -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let currentTerm: () -> String
    @ObservationIgnored let courses: PenPalCourseLookups
    @ObservationIgnored private let gate = FullSyncGate()
    @ObservationIgnored private var asked: SignIn?

    init(
        list: ImportedClassTableStore = .shared, preferences: PenPalPreferences = .shared,
        client: PenPalClient = PenPalClient(),
        listRead: @escaping @MainActor ([ImportedPerson], [UUID]?, SignIn) async -> Void = PenPalRefresh.tell,
        now: @escaping () -> Date = { Date() },
        currentTerm: @escaping () -> String = { SchoolTerms.byDate },
        classTerm: @escaping () -> String = { SchoolTerms.ofClasses },
        lookUpTerm: @escaping PenPalCourseLookups.TermLookup = PenPalCourseLookups.atSchool
    ) {
        self.list = list
        self.preferences = preferences
        self.client = client
        self.listRead = listRead
        self.now = now
        self.currentTerm = currentTerm
        courses = PenPalCourseLookups(list: list, classTerm: classTerm, lookUpTerm: lookUpTerm)
    }

    func show(_ items: [PenPalAPI.Assignment], of id: UUID) {
        assignments[id] = Assignments(version: "", items: items)
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.assignments = [:]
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

    /// The Mac shows pen pals' class tables, and has neither their page nor the notifications page.
    private static func tell(_ people: [ImportedPerson], _ requests: [UUID]?, for signIn: SignIn) async {
        #if os(iOS)
        InboxStore.shared.note(penPals: people, for: signIn)
        await PenPalRequestStore.shared.listed(requests, penPals: Set(people.filter { $0.penPal != nil }.compactMap(\.studentId)), for: signIn)
        #endif
    }

    private func mayRead(for signIn: SignIn) -> Bool {
        signIn.isCurrent && Defaults[.cloudSyncEnabled]
    }

    private func run() async {
        guard let signIn = asked, mayRead(for: signIn) else { return }
        do {
            let read = try await client.list(etag: list.penPalsETag, for: signIn)
            if let read {
                guard take(read.list, etag: read.etag, for: signIn) else { return }
            }
            await listRead(list.people, read.map { $0.list.receivedRequests ?? [] }, signIn)
        } catch {
            AppLogger.sync.error("pen pal list failed: \(error.localizedDescription, privacy: .private)")
            return
        }
        for id in list.people.filter({ $0.penPal != nil }).map(\.id) {
            for shared in Shared.allCases { await read(shared, of: id, for: signIn) }
        }
        courses.lookUpClassTerm(for: signIn) { [weak self] in self?.mayRead(for: signIn) == true }
    }

    private func take(_ answer: PenPalAPI.List, etag: String?, for signIn: SignIn) -> Bool {
        guard mayRead(for: signIn) else { return false }
        let listed = Set(answer.penPals.map(\.id))
        var people = list.people.filter { $0.penPal == nil || listed.contains($0.id) }
        var replaced: [UUID: UUID] = [:], narrowed: Set<UUID> = []
        for penPal in answer.penPals {
            if let index = people.firstIndex(where: { $0.id == penPal.id }) {
                let before = people[index].penPal?.allowsMe
                people[index].penPal?.take(penPal)
                if penPal.allowsMe.sharesFewerTerms(than: before) { narrowed.insert(penPal.id) }
                people[index].dropUnsharedClassTables(sharedBefore: before, currentTerm: currentTerm())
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
        let kept = assignments.filter { !narrowed.contains($0.key) && record($0.key)?.mayRead(.assignments) == true }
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
    var unfinished: [PenPalAPI.Assignment] { items.filter { !$0.done } }
}
