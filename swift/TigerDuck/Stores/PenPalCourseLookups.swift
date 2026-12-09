import Foundation
import os

/// Looks up the details of the courses a pen pal's class table lists by number. A term of a
/// class table as last read is looked up once while the app runs unless the lookup failed: a
/// number the school does not list stays without details, and would be looked up on every draw.
@MainActor
final class PenPalCourseLookups {
    typealias TermLookup = @MainActor (_ semester: String, _ courseNos: [String]) async -> [SDCourse]?

    nonisolated static let atSchool: TermLookup = { semester, courseNos in
        guard await NetworkMonitor.shared.isReachable() else { return nil }
        do {
            return try await SchoolRefresh.importedCourses(semester: semester, courseNos: courseNos)
        } catch {
            AppLogger.sync.error("pen pal course lookup failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    private let list: ImportedClassTableStore
    private let currentTerm: () -> String
    private let lookUpTerm: TermLookup
    private var claimed = Set<String>()
    private(set) var running: Task<Void, Never>?

    init(list: ImportedClassTableStore, currentTerm: @escaping () -> String, lookUpTerm: @escaping TermLookup) {
        self.list = list
        self.currentTerm = currentTerm
        self.lookUpTerm = lookUpTerm
    }

    private static func key(_ person: ImportedPerson, _ semester: String) -> String {
        "\(person.id)|\(semester)|\(person.importedAt.timeIntervalSinceReferenceDate)"
    }

    func claim(_ person: ImportedPerson, semester: String) -> Bool {
        claimed.insert(Self.key(person, semester)).inserted
    }

    func release(_ person: ImportedPerson, semester: String) {
        claimed.remove(Self.key(person, semester))
    }

    func forget() {
        claimed = []
    }

    /// The widgets draw the current term without the pen pal ever being shown; an earlier term is
    /// looked up when it is shown. The lookups run on their own, so a slow answer from the school
    /// holds up neither the next pen pal's reads nor the next refresh.
    func lookUpCurrentTerm(for signIn: SignIn, while mayRead: @escaping @MainActor () -> Bool) {
        running = Task { [weak self] in
            for id in self?.list.people.filter({ $0.penPal != nil }).map(\.id) ?? [] where mayRead() {
                await self?.lookUpCurrentTerm(of: id, for: signIn)
            }
        }
    }

    private func lookUpCurrentTerm(of id: UUID, for signIn: SignIn) async {
        let semester = currentTerm()
        guard let person = list.people.first(where: { $0.id == id }), person.lacksDetails(in: semester),
              let term = person.terms.first(where: { $0.semester == semester }), claim(person, semester: semester)
        else { return }
        let held = term.courses.filter { term.courseNos.contains($0.courseNo) }
        let missing = term.courseNos.filter { number in !held.contains { $0.courseNo == number } }
        let found = await lookUpTerm(semester, missing)
        let saved = found.map {
            list.updateCourses(
                id, semester: semester, courseNos: term.courseNos, courses: held + $0, importedAt: person.importedAt, for: signIn
            )
        }
        if saved == nil || saved == .failed { release(person, semester: semester) }
    }
}
