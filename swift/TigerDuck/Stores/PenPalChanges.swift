import Foundation

@MainActor
final class DemoPenPalBlocks {
    static let shared = DemoPenPalBlocks()

    private var held = SignInBound<[PenPalAPI.Block]>(empty: [])

    /// Newest first, as the backend lists them.
    var blocks: [PenPalAPI.Block] { held.value }

    func add(_ student: PenPalAPI.Block, for signIn: SignIn) {
        held.set([student] + blocks.filter { $0.id != student.id }, for: signIn)
    }

    func remove(_ studentId: String, for signIn: SignIn) {
        held.set(blocks.filter { $0.id != studentId }, for: signIn)
    }
}

/// The list takes a change to a pen pal only after the backend did.
@MainActor
struct PenPalChanges {
    var list: ImportedClassTableStore = .shared
    var client = PenPalClient()
    var demoBlocks = DemoPenPalBlocks.shared
    var readListAgain: @MainActor (SignIn) -> Void = { SchoolRefresh.penPals(for: $0) }

    /// The demo account's pen pal is on no backend, so its changes are the list's alone.
    func allow(_ shared: ImportedPerson.PenPal.Switch, _ value: Bool, of id: UUID, for signIn: SignIn) async throws {
        do {
            let answered = signIn.isDemo ? nil : try await client.allow(PenPalAPI.AllowChange(shared, value), of: id, for: signIn).iAllow
            edit(for: signIn) { people in
                guard let index = people.firstIndex(where: { $0.id == id }), var allows = people[index].penPal?.iAllow else { return }
                allows[shared] = value
                people[index].penPal?.iAllow = answered ?? allows
            }
        } catch PenPalAPI.Refusal.penPalNotFound {
            remove(id, for: signIn)
        }
    }

    /// Whether turning TigerSync or course sync off on this device pauses the student's pen
    /// pals; nil when the backend did not say.
    func isLastSharingDevice(for signIn: SignIn) async -> Bool? {
        if signIn.isDemo { return false }
        do {
            return try await client.list(etag: nil, for: signIn)?.list.lastSharingDevice
        } catch {
            AppLogger.breadcrumb("last sharing device not read: \(error)", category: "penPals")
            return nil
        }
    }

    /// `person` as the student saw them: the list may have dropped them since.
    func end(_ person: ImportedPerson, blocking: Bool = false, for signIn: SignIn) async throws {
        do {
            if !signIn.isDemo { try await client.end(person.id, blocking: blocking, for: signIn) }
        } catch PenPalAPI.Refusal.penPalNotFound {
            // The other student or another device ended it first.
        }
        // The backend says nothing of a block it passed over, as the other student had ended the pairing.
        if blocking, let studentId = person.studentId {
            if signIn.isDemo {
                demoBlocks.add(PenPalAPI.Block(studentId: studentId, name: person.penPal?.name), for: signIn)
            } else {
                try await client.refuseRequest(from: studentId, blocking: true, for: signIn)
            }
        }
        remove(person.id, for: signIn)
    }

    private func remove(_ id: UUID, for signIn: SignIn) {
        edit(for: signIn) { people in people.removeAll { $0.id == id && $0.penPal != nil } }
    }

    /// The list is read whole after a change. The ETag held names the list before it, which the
    /// backend's can match again once another device undoes the change, and a read that began
    /// before the change can land after it with the older list.
    private func edit(for signIn: SignIn, _ change: (inout [ImportedPerson]) -> Void) {
        list.update(for: signIn, penPalsETag: .some(nil), change)
        readListAgain(signIn)
    }
}

@MainActor
@Observable
final class PenPalSwitchesModel {
    @ObservationIgnored private let changes: PenPalChanges
    @ObservationIgnored private let isConnected: @MainActor () -> Bool
    private var sending: PenPalAPI.Allows?
    private(set) var isEnding = false
    var asksToEnd = false
    private(set) var failure = Failure.offline
    var showsFailed = false

    enum Failure: Equatable {
        case offline, change, end

        var titleKey: LocalizedStringResource {
            switch self {
            case .offline: "error_network_unavailable"
            case .change: "pen_pal_change_failed"
            case .end: "pen_pal_end_failed"
            }
        }
    }

    init(changes: PenPalChanges? = nil, isConnected: @escaping @MainActor () -> Bool = { NetworkMonitor.shared.isConnected }) {
        self.changes = changes ?? PenPalChanges()
        self.isConnected = isConnected
    }

    /// An expired session whose renewal found no network fails as `notSignedIn` before any request.
    private func failure(for error: any Error, otherwise: Failure) -> Failure {
        if TransientRetry.isOffline(error) { return .offline }
        if case PushAPIError.notSignedIn = error, !isConnected() { return .offline }
        return otherwise
    }

    var isBusy: Bool { sending != nil || isEnding }

    func shown(_ stored: PenPalAPI.Allows) -> PenPalAPI.Allows { sending ?? stored }

    @discardableResult
    func set(
        _ shared: ImportedPerson.PenPal.Switch, to value: Bool, of id: UUID, from stored: PenPalAPI.Allows, for signIn: SignIn
    ) -> Task<Void, Never>? {
        guard !isBusy else { return nil }
        var wanted = stored
        wanted[shared] = value
        sending = wanted
        return Task {
            do {
                try await changes.allow(shared, value, of: id, for: signIn)
            } catch {
                failure = failure(for: error, otherwise: .change)
                showsFailed = true
            }
            sending = nil
        }
    }

    @discardableResult
    func end(_ person: ImportedPerson, blocking: Bool = false, for signIn: SignIn) -> Task<Void, Never>? {
        guard !isBusy else { return nil }
        isEnding = true
        return Task {
            do {
                try await changes.end(person, blocking: blocking, for: signIn)
            } catch {
                failure = failure(for: error, otherwise: .end)
                showsFailed = true
            }
            isEnding = false
        }
    }
}

nonisolated extension PenPalAPI.Allows {
    func sharesFewerTerms(than before: Self?) -> Bool {
        guard let before else { return false }
        return (before.latestClassTable && !latestClassTable) || (before.pastClassTables && !pastClassTables)
    }

    subscript(shared: ImportedPerson.PenPal.Switch) -> Bool {
        get {
            switch shared {
            case .latestClassTable: latestClassTable
            case .pastClassTables: pastClassTables
            case .clubs: clubs
            case .assignments: assignments
            }
        }
        set {
            switch shared {
            case .latestClassTable: latestClassTable = newValue
            case .pastClassTables: pastClassTables = newValue
            case .clubs: clubs = newValue
            case .assignments: assignments = newValue
            }
        }
    }
}

nonisolated extension PenPalAPI.AllowChange {
    init(_ shared: ImportedPerson.PenPal.Switch, _ value: Bool) {
        switch shared {
        case .latestClassTable: self.init(latestClassTable: value)
        case .pastClassTables: self.init(pastClassTables: value)
        case .clubs: self.init(clubs: value)
        case .assignments: self.init(assignments: value)
        }
    }
}

nonisolated enum PenPalPausingSwitch: Sendable {
    case tigerSync, courses
}
