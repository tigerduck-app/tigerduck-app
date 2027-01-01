import Foundation

@MainActor
@Observable
final class ShownPersonModel {
    typealias TermLookup = @MainActor (
        _ semester: String, _ courseNos: [String], _ current: [CourseStore.Course]
    ) async -> [CourseStore.Course]?

    @ObservationIgnored let store: ImportedClassTableStore
    let penPal: PenPalSwitchesModel
    @ObservationIgnored private let lookUpTerm: TermLookup
    private var displayedPerson: ImportedPerson?

    var isRenamingPerson = false
    var nicknameDraft = ""
    var isDeletingPerson = false
    private(set) var personInAlert: ImportedPerson?
    var failures = Failures()
    private(set) var isRefreshing = false

    init(store: ImportedClassTableStore, lookUpTerm: @escaping TermLookup) {
        self.store = store
        self.lookUpTerm = lookUpTerm
        penPal = PenPalSwitchesModel(changes: PenPalChanges(list: store))
        displayedPerson = store.shownPerson
    }

    var shownPerson: ImportedPerson? {
        guard let displayedPerson else { return nil }
        return store.people.first { $0.id == displayedPerson.id } ?? displayedPerson
    }

    func showStoredPerson() {
        displayedPerson = store.shownPerson
    }

    func showNobody() {
        displayedPerson = nil
    }

    private var typedNickname: String { nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var nicknamePlaceholder: String { personInAlert?.defaultNickname ?? "" }

    var canSaveNickname: Bool {
        !typedNickname.isEmpty || !nicknamePlaceholder.isEmpty
    }

    func startRenamingPerson(_ person: ImportedPerson? = nil) {
        guard let person = person ?? shownPerson else { return }
        personInAlert = person
        nicknameDraft = person.nickname == person.defaultNickname ? "" : person.nickname
        isRenamingPerson = true
    }

    func saveNickname() {
        guard let personInAlert else { return }
        let name = typedNickname.isEmpty ? nicknamePlaceholder : typedNickname
        if store.rename(personInAlert.id, to: name, for: AccountSession.school.currentSignIn) == .failed { failures.showsSaveFailed = true }
    }

    func startDeletingPerson(_ person: ImportedPerson? = nil) {
        guard let person = person ?? shownPerson else { return }
        personInAlert = person
        isDeletingPerson = true
    }

    func deletePersonInAlert() {
        guard let personInAlert else { return }
        if store.delete(personInAlert.id, for: AccountSession.school.currentSignIn) == .failed { failures.showsSaveFailed = true }
    }

    func startEndingPenPal(_ person: ImportedPerson? = nil) {
        guard let person = person ?? shownPerson, person.penPal != nil, !penPal.isBusy else { return }
        personInAlert = person
        penPal.asksToEnd = true
    }

    func endPenPalInAlert(blocking: Bool = false) {
        guard let personInAlert else { return }
        penPal.end(personInAlert, blocking: blocking, for: AccountSession.school.currentSignIn)
    }

    struct Failures {
        var showsLookupFailed = false
        var showsSaveFailed = false
    }

    enum TermRefresh {
        case lookedUpWhileShown
        case nothingToShow
    }

    /// SwiftUI cancels a `refreshable` action when the view it belongs to updates during it, and
    /// `read` updates the view, so the refresh runs in a task of its own.
    func refresh(
        semester: String, for signIn: SignIn, after read: @escaping @MainActor () async -> Void
    ) async -> TermRefresh {
        let pulled = shownPerson?.id
        return await Task {
            await read()
            guard signIn.isCurrent, let pulled else { return .nothingToShow }
            return await refresh(pulled, semester: semester, for: signIn)
        }.value
    }

    private func refresh(_ id: UUID, semester: String, for signIn: SignIn) async -> TermRefresh {
        guard !signIn.isDemo, !isRefreshing, let person = store.people.first(where: { $0.id == id || $0.importID == id }),
              let term = person.terms.first(where: { $0.semester == semester }) else { return .nothingToShow }
        isRefreshing = true
        defer { isRefreshing = false }
        guard let refreshed = await lookUpTerm(term.semester, term.courseNos, term.courses) else {
            failures.showsLookupFailed = store.shownPersonID == person.id
            return .nothingToShow
        }
        let change = store.updateCourses(
            person.id, semester: term.semester, courseNos: term.courseNos, courses: refreshed,
            importedAt: person.importedAt, for: signIn
        )
        if change == .failed { failures.showsSaveFailed = true }
        return shownPerson?.id == person.id ? .lookedUpWhileShown : .nothingToShow
    }
}
