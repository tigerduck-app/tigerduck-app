import Foundation

@MainActor
@Observable
final class ShownPersonModel {
    typealias TermLookup = @MainActor (
        _ semester: String, _ courseNos: [String], _ current: [CourseStore.Course]
    ) async -> [CourseStore.Course]?

    @ObservationIgnored let store: ImportedClassTableStore
    @ObservationIgnored private let lookUpTerm: TermLookup
    private var displayedPerson: ImportedPerson?

    var isRenamingPerson = false
    var nicknameDraft = ""
    var isDeletingPerson = false
    private(set) var personInAlert: ImportedPerson?
    var showsLookupFailed = false
    var showsSaveFailed = false
    private(set) var isRefreshing = false

    init(store: ImportedClassTableStore, lookUpTerm: @escaping TermLookup) {
        self.store = store
        self.lookUpTerm = lookUpTerm
        displayedPerson = store.shownPerson
    }

    var shownPerson: ImportedPerson? {
        guard let displayedPerson else { return nil }
        return store.people.first { $0.id == displayedPerson.id } ?? displayedPerson
    }

    func showStoredPerson() {
        displayedPerson = store.shownPerson
    }

    var canSaveNickname: Bool {
        !nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func startRenamingPerson(_ person: ImportedPerson? = nil) {
        guard let person = person ?? shownPerson else { return }
        personInAlert = person
        nicknameDraft = person.nickname
        isRenamingPerson = true
    }

    func saveNickname() {
        guard let personInAlert else { return }
        if store.rename(personInAlert.id, to: nicknameDraft, for: AccountSession.school.currentSignIn) == .failed { showsSaveFailed = true }
    }

    func startDeletingPerson(_ person: ImportedPerson? = nil) {
        guard let person = person ?? shownPerson else { return }
        personInAlert = person
        isDeletingPerson = true
    }

    func deletePersonInAlert() {
        guard let personInAlert else { return }
        if store.delete(personInAlert.id, for: AccountSession.school.currentSignIn) == .failed { showsSaveFailed = true }
    }

    enum TermRefresh {
        case lookedUpWhileShown
        case nothingToShow
    }

    func refresh(semester: String) async -> TermRefresh {
        await AccountSession.school.withSignIn { await refresh(semester: semester, for: $0) }
    }

    /// A pen pal's term arrives as course numbers; one shown without its details is looked up
    /// once, and `onLookedUp` runs if the pen pal is still shown. A failure says nothing, as the
    /// student asked for nothing, and leaves the term to be looked up when it is drawn again.
    @discardableResult
    func lookUpMissingDetails(semester: String, onLookedUp: @escaping @MainActor () -> Void) -> Task<Void, Never>? {
        guard !isRefreshing, let person = shownPerson, person.penPal != nil, person.lacksDetails(in: semester),
              PenPalRefresh.shared.courses.claim(person, semester: semester) else { return nil }
        return Task {
            var refreshed = TermRefresh.nothingToShow
            if shownPerson?.id == person.id {
                refreshed = await AccountSession.school.withSignIn { await refresh(semester: semester, quietly: true, for: $0) }
            }
            if refreshed == .lookedUpWhileShown {
                onLookedUp()
            } else {
                PenPalRefresh.shared.courses.release(person, semester: semester)
            }
        }
    }

    private func refresh(semester: String, quietly: Bool = false, for signIn: SignIn) async -> TermRefresh {
        guard !isRefreshing, let person = shownPerson,
              let term = person.terms.first(where: { $0.semester == semester }) else { return .nothingToShow }
        isRefreshing = true
        defer { isRefreshing = false }
        guard let refreshed = await lookUpTerm(term.semester, term.courseNos, term.courses) else {
            if !quietly { showsLookupFailed = true }
            return .nothingToShow
        }
        let change = store.updateCourses(
            person.id, semester: term.semester, courseNos: term.courseNos, courses: refreshed,
            importedAt: person.importedAt, for: signIn
        )
        if change == .failed, !quietly { showsSaveFailed = true }
        return shownPerson?.id == person.id ? .lookedUpWhileShown : .nothingToShow
    }
}
