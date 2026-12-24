import Foundation
import Observation
import TigerDuckCore

struct ImportedPerson: Identifiable {
    /// Where the class table switcher lists someone: in the double tap's rotation, which the menu
    /// lists under the user, in the menu on their own, or in the menu's Other submenu.
    nonisolated enum Placement: String, CaseIterable {
        case rotation, longPressMenu, other
    }

    struct Term {
        let semester: String
        let courseNos: [String]
        let courses: [SDCourse]
    }

    let id: UUID
    let studentId: String?
    var nickname: String
    var importedAt: Date
    var sharedAt: Date?
    var terms: [Term]
    var placement = Placement.rotation
    var penPal: PenPal?
    /// The id of the imported class table this pen pal took the place of, which a widget set to
    /// it still asks for.
    var importID: UUID?

    var semesters: [String] { terms.map(\.semester).sorted { AcademicTerm.precedes($1, $0) } }

    func semester(keeping current: String) -> String {
        semesters.contains(current) ? current : semesters.first ?? current
    }

    func courses(in semester: String) -> [SDCourse] {
        let courses = terms.first { $0.semester == semester }?.courses ?? []
        let colors = ownerColors(in: semester)
        for course in courses { course.ownerColorHex = penPal == nil ? nil : ColorState.hex(of: course.courseNo, in: colors) }
        return courses
    }
}

@Observable
final class ImportedClassTableStore: AccountScoped {
    static let shared = ImportedClassTableStore(
        fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TigerDuckData", isDirectory: true)
            .appendingPathComponent(fileName),
        ownSync: CloudSyncPreference()
    )
    private static let fileName = "imported_class_tables.json"

    private(set) var people: [ImportedPerson] = [] {
        didSet { revision &+= 1 }
    }

    private(set) var revision = 0

    private var picked = ShownClassTablePick()
    @ObservationIgnored private let ownSync: CloudSyncPreference?

    /// A device reads pen pals only while its own TigerSync is on. With it off it draws none of
    /// them, not even as last read, and the list alone still names them.
    var drawn: [ImportedPerson] { listsPenPalsAsPaused ? people.filter { $0.penPal == nil } : people }
    var listsPenPalsAsPaused: Bool { ownSync?.pausesPenPals == true }
    var hasPenPals: Bool { people.contains { $0.penPal != nil } }

    var shownPerson: ImportedPerson? { drawn.first { $0.id == picked.id } }
    var shownPersonID: UUID? { shownPerson?.id }

    var shownTable: ShownTable {
        ShownTable(personID: shownPersonID, importedAt: shownPerson?.importedAt, courseRevision: picked.courseRevision)
    }

    struct ShownTable: Equatable {
        let personID: UUID?
        let importedAt: Date?
        let courseRevision: Int
    }

    /// Runs after the student renamed or moved someone.
    @ObservationIgnored var onEdit: (@MainActor (SignIn) -> Void)?
    /// The ETag of the pen pal list the pen pals were last read from, kept in the file with them.
    private(set) var penPalsETag: String?

    var hasImportedClassTables: Bool { !people.isEmpty }

    @ObservationIgnored private var owner: String?
    private let file: ImportedClassTableFile
    private let signedInStudentId: () -> String?
    @ObservationIgnored private var mayWrite = true

    init(
        fileURL: URL,
        signedInStudentId: @escaping () -> String? = {
            KeychainManager.loadString(key: AppConstants.KeychainKeys.studentId)
        },
        ownSync: CloudSyncPreference? = nil
    ) {
        self.ownSync = ownSync
        file = ImportedClassTableFile(url: fileURL)
        self.signedInStudentId = signedInStudentId
        load()
        ownSync?.onChange { [weak self] on in
            guard let self, hasPenPals else { return }
            if !on, people.contains(where: { $0.id == self.picked.id && $0.penPal != nil }) { picked.show(nil) }
            revision &+= 1
        }
    }

    func person(withStudentId studentId: String) -> ImportedPerson? {
        people.first { $0.studentId == studentId }
    }

    /// False for a pen pal whose class table is read live, or whom this device does not draw.
    func takesShareCode(_ person: ImportedPerson) -> Bool {
        guard let penPal = person.penPal else { return true }
        return !listsPenPalsAsPaused && !penPal.mayRead(.classTable)
    }

    @discardableResult
    func add(
        _ code: ClassTableShareCode,
        nickname: String,
        courses: [String: [SDCourse]],
        importedAt: Date = Date(),
        for signIn: SignIn
    ) -> ImportedPerson? {
        let account = signedInStudentId()
        if let account { accountDidSignIn(studentId: account, for: signIn) }
        let terms = code.terms.map {
            ImportedPerson.Term(semester: $0.semester, courseNos: $0.courseNos, courses: courses[$0.semester] ?? [])
        }

        var updated = people
        var person: ImportedPerson
        if let studentId = code.studentId, let index = people.firstIndex(where: { $0.studentId == studentId }) {
            person = people[index]
            guard takesShareCode(person) else { return person }
            person.importedAt = importedAt
            person.sharedAt = code.sharedAt
            person.terms = terms
            person.penPal?.applied.classTable = nil
            updated[index] = person
        } else {
            let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            person = ImportedPerson(
                id: UUID(), studentId: code.studentId, nickname: name,
                importedAt: importedAt, sharedAt: code.sharedAt, terms: terms
            )
            updated.append(person)
        }
        let newOwner = account ?? owner
        guard save(people: updated, owner: newOwner, for: signIn) else { return nil }
        people = updated
        owner = newOwner
        return person
    }

    enum Change: Equatable { case saved, skipped, failed }

    @discardableResult
    func rename(_ id: UUID, to nickname: String, for signIn: SignIn) -> Change {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = people.firstIndex(where: { $0.id == id }) else { return .skipped }
        var updated = people
        updated[index].nickname = name
        guard save(people: updated, owner: owner, for: signIn) else { return .failed }
        people = updated
        onEdit?(signIn)
        return .saved
    }

    @discardableResult
    func updateCourses(
        _ id: UUID, semester: String, courseNos: [String], courses: [SDCourse], importedAt: Date, for signIn: SignIn
    ) -> Change {
        guard let index = people.firstIndex(where: { $0.id == id }), people[index].importedAt == importedAt,
              people[index].terms.contains(where: { $0.semester == semester && $0.courseNos == courseNos })
        else { return .skipped }
        var updated = people
        updated[index].terms = people[index].terms.map { term in
            term.semester == semester
                ? ImportedPerson.Term(semester: semester, courseNos: courseNos, courses: courses)
                : term
        }
        guard save(people: updated, owner: owner, for: signIn) else { return .failed }
        people = updated
        picked.courseRevision += 1
        return .saved
    }

    func showPrevious() {
        if !picked.showPrevious(among: drawn.map(\.id)) { showNext() }
    }

    /// Moves someone into `placement`, right before `next`, or after everyone there without one.
    @discardableResult
    func move(_ id: UUID, to placement: ImportedPerson.Placement, before next: UUID?, for signIn: SignIn) -> Change {
        guard var moving = people.first(where: { $0.id == id }), next != id else { return .skipped }
        moving.placement = placement
        var updated = people.filter { $0.id != id }
        let index = next.flatMap { next in updated.firstIndex { $0.id == next && $0.placement == placement } }
        updated.insert(moving, at: index ?? updated.endIndex)
        guard save(people: updated, owner: owner, for: signIn) else { return .failed }
        people = updated
        onEdit?(signIn)
        return .saved
    }

    func showNext() {
        picked.showNext(in: drawn.filter { $0.placement == .rotation }.map(\.id), after: shownPersonID)
    }

    @discardableResult
    func delete(_ id: UUID, for signIn: SignIn) -> Change {
        guard people.contains(where: { $0.id == id && $0.penPal == nil }) else { return .skipped }
        let updated = people.filter { $0.id != id }
        let newOwner = updated.isEmpty ? nil : owner
        guard save(people: updated, owner: newOwner, for: signIn) else { return .failed }
        people = updated
        owner = newOwner
        if picked.id == id { picked.show(nil) }
        return .saved
    }

    /// Saves the list `edit` leaves, with the pen pal list's ETag when one is given. A shown person
    /// the edit removed gives way to the user's own class table.
    @discardableResult
    func update(
        for signIn: SignIn, penPalsETag etag: String?? = nil, _ edit: (inout [ImportedPerson]) -> Void
    ) -> Change {
        var updated = people
        edit(&updated)
        let newOwner = updated.isEmpty ? nil : owner ?? signedInStudentId()
        guard save(people: updated, owner: newOwner, etag: etag, for: signIn) else { return .failed }
        people = updated
        owner = newOwner
        if let etag { penPalsETag = etag }
        if let id = picked.id, !updated.contains(where: { $0.id == id }) { picked.show(nil) }
        return .saved
    }

    func show(_ id: UUID?) {
        guard id == nil || drawn.contains(where: { $0.id == id }) else { return }
        picked.show(id)
    }

    func requestSignOut(unsyncedData: Bool, confirm: ([String]) -> Void, signOut: () -> Void) {
        let lines = [
            unsyncedData ? String(localized: "settings_sign_out_unsynced_data") : nil,
            people.contains(where: \.isClassTableOnThisDeviceAlone) ? String(localized: "settings_sign_out_imported_tables") : nil,
        ].compactMap { $0 }
        if lines.isEmpty { signOut() } else { confirm(lines) }
    }

    static func forgetAccount(in storage: AccountStorage) {
        ImportedClassTableFile.remove(at: storage.folders.persistent.appendingPathComponent(fileName))
    }

    func removeAll() {
        people = []
        picked = ShownClassTablePick()
        owner = nil
        penPalsETag = nil
        mayWrite = true
        ImportedClassTableFile.remove(at: file.url)
    }

    func accountDidSignIn(studentId: String, for signIn: SignIn) {
        guard !people.isEmpty else { return }
        if let owner, owner != studentId {
            removeAll()
        } else if owner == nil {
            owner = studentId
            save(people: people, owner: owner, for: signIn)
        }
    }

    private func load() {
        switch file.load() {
        case .missing:
            break
        case .unreadable:
            mayWrite = false
        case .contents(let contents):
            owner = contents.owner
            penPalsETag = contents.penPalsETag
            people = contents.people.map(ImportedPerson.init)
        }
    }

    @discardableResult
    private func save(people: [ImportedPerson], owner: String?, etag: String?? = nil, for signIn: SignIn) -> Bool {
        guard mayWrite, signIn.isCurrent else { return false }
        return file.save(.init(owner: owner, people: people.map(\.stored), penPalsETag: etag ?? penPalsETag))
    }
}

private extension ImportedPerson {
    init(_ stored: ImportedClassTableFile.Person) {
        self.init(
            id: stored.id, studentId: stored.studentId, nickname: stored.nickname, importedAt: stored.importedAt,
            sharedAt: stored.sharedAt,
            terms: stored.terms.map { term in
                Term(semester: term.semester, courseNos: term.courseNos, courses: term.courses.map { $0.toSDCourse() })
            },
            placement: stored.placement.flatMap(Placement.init) ?? .rotation,
            penPal: stored.penPal,
            importID: stored.importID
        )
    }

    var stored: ImportedClassTableFile.Person {
        ImportedClassTableFile.Person(
            id: id, studentId: studentId, nickname: nickname, importedAt: importedAt, sharedAt: sharedAt,
            terms: terms.map { term in
                ImportedClassTableFile.Term(
                    semester: term.semester, courseNos: term.courseNos, courses: term.courses.map { CachedCourse(from: $0) }
                )
            },
            placement: placement.rawValue,
            penPal: penPal,
            importID: importID
        )
    }
}
