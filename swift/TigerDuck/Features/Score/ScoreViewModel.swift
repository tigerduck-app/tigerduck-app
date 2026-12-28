import Defaults
import Foundation
import SwiftUI
import TigerDuckCore

@Observable
@MainActor
final class ScoreViewModel {

    enum RankingScope: String, CaseIterable, Identifiable {
        case semester
        case cumulative

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .semester:   return String(localized: "score_scope_semester")
            case .cumulative: return String(localized: "score_scope_cumulative")
            }
        }
    }

    private(set) var report: ScoreReport = .empty
    private var reportStudentId: String?
    private(set) var cachedAt: Date?
    private(set) var groupedCourses: [(term: String, courses: [CourseGrade])] = []
    private(set) var gpaTrend: [GPATrendPoint] = []
    private(set) var errorMessage: String?

    private var inFlightRefresh: RefreshOwner? {
        didSet { refreshing.value = inFlightRefresh != nil }
    }
    var isRefreshing: Bool { inFlightRefresh != nil }
    let refreshing = StateSignal(false)

    private struct RefreshOwner: Equatable {
        let studentId: String
        let signIn: SignIn
    }

    var rankingScope: RankingScope = .semester

    var collapsedTerms: Set<String> = []

    @ObservationIgnored private let reports: ScoreReports

    init(reports: ScoreReports = ScoreReports()) {
        self.reports = reports
    }

    private func apply(_ newReport: ScoreReport, cachedAt date: Date) {
        cachedAt = date
        show(newReport)
        applyDefaultCollapseRule()
    }

    private func show(_ schoolReport: ScoreReport) {
        let newReport = schoolReport.applying(Defaults[.manualGrades])
        report = newReport
        groupedCourses = Dictionary(grouping: newReport.courses, by: \.term)
            .map { (term: $0.key, courses: $0.value.sorted { ($0.index ?? 0) < ($1.index ?? 0) }) }
            .sorted { AcademicTerm.precedes($1.term, $0.term) }
        gpaTrend = GPATrendPoint.trend(for: newReport)
    }

    func pickGrade(_ grade: ManualGrade?, for course: CourseGrade, signIn: SignIn) {
        guard report.courses.contains(where: { $0.id == course.id }) else { return }
        SchoolAccountKeys.pickGrade(grade, for: course, signIn: signIn)
        show(report)
    }

    func current(_ course: CourseGrade) -> CourseGrade {
        report.courses.first { $0.id == course.id } ?? course
    }

    func gpaPoint(for term: String) -> GPATrendPoint? {
        gpaTrend.first { $0.term == term }
    }

    var hasContent: Bool {
        !report.courses.isEmpty || !report.rankings.isEmpty
    }

    func load(authService: AuthService) {
        let studentId = authService.storedStudentId
        showCachedReport(for: studentId)
        guard studentId != nil else { return }

        let signIn = authService.session.currentSignIn
        Task { await self.refresh(authService: authService, force: false, for: signIn) }
    }

    func showCachedReport(for studentId: String?) {
        switchAccount(to: studentId)
        guard let studentId, report == .empty,
              let cached = reports.cached(studentId: studentId) else { return }
        apply(cached.report, cachedAt: cached.cachedAt)
    }

    private func switchAccount(to studentId: String?) {
        guard studentId != reportStudentId else { return }
        reportStudentId = studentId
        report = .empty
        cachedAt = nil
        groupedCourses = []
        gpaTrend = []
        collapsedTerms = []
        errorMessage = nil
        inFlightRefresh = nil
    }

    @discardableResult
    func triggerRefresh(authService: AuthService, force: Bool = true) -> Task<Void, Never> {
        if force { TransientRetry.hurry() }
        guard !isRefreshing else { return Task {} }
        // Pinned to MainActor: `refresh` writes `manager.loadingState` and `@Observable` state that
        // SwiftUI reads on main, and a `Task` without an actor inherits the enclosing isolation, so
        // it could resume on a background executor after the network await.
        let signIn = authService.session.currentSignIn
        return Task { @MainActor [weak self] in
            await self?.refresh(authService: authService, force: force, for: signIn)
        }
    }

    var failedOffline: Bool { errorMessage == Self.offlineMessage }
    private static var offlineMessage: String { String(localized: "error_network_unavailable") }

    func refresh(authService: AuthService, force: Bool = true, for signIn: SignIn) async {
        guard let studentId = authService.storedStudentId,
              let password = authService.storedPassword else {
            switchAccount(to: nil)
            errorMessage = String(localized: "common_not_signed_in")
            return
        }
        guard !signIn.isDemo else {
            switchAccount(to: studentId)
            return
        }
        await refresh(
            for: studentId,
            signIn: signIn,
            isReachable: { await NetworkMonitor.shared.isReachable() },
            fetch: { [reports] in
                try await reports.fetch(studentId: studentId, password: password, force: force, for: signIn)
            }
        )
    }

    func refresh(
        for studentId: String,
        signIn: SignIn,
        isReachable: () async -> Bool,
        fetch: () async throws -> (report: ScoreReport, cachedAt: Date),
        reports override: ScoreReports? = nil,
        tracker: ServerStatusTracker? = nil
    ) async {
        let manager = (override ?? reports).indicator
        switchAccount(to: studentId)
        let owner = RefreshOwner(studentId: studentId, signIn: signIn)
        guard inFlightRefresh != owner else { return }
        inFlightRefresh = owner
        defer { if inFlightRefresh == owner { inFlightRefresh = nil } }
        errorMessage = nil
        manager.loadingState = .loading
        let starts = manager.loadingStarts
        let reachable = await TransientRetry.reachable(isReachable)
        guard signIn.isCurrent, inFlightRefresh == owner else {
            if manager.loadingStarts == starts, manager.loadingState == .loading {
                manager.loadingState = .loaded
            }
            return
        }
        guard reachable else {
            errorMessage = Self.offlineMessage
            manager.loadingState = .offline
            return
        }

        let outcome: Result<(report: ScoreReport, cachedAt: Date), any Error>
        do {
            outcome = .success(try await TransientRetry.run {
                #if DEBUG
                try await ServerFailureSimulator.shared.check(.scoreSystem)
                #endif
                return try await fetch()
            })
        } catch {
            outcome = .failure(error)
        }
        guard signIn.isCurrent, inFlightRefresh == owner else {
            if manager.loadingStarts == starts, manager.loadingState == .loading {
                manager.loadingState = .loaded
            }
            return
        }
        switch outcome {
        case .success(let fresh):
            apply(fresh.report, cachedAt: fresh.cachedAt)
            (tracker ?? .shared).set(.ok, for: .scoreSystem)
            manager.loadingState = .loaded
        case .failure(let error):
            (tracker ?? .shared).set(.failed, for: .scoreSystem)
            errorMessage = error.localizedDescription
            manager.loadingState = .error(error.localizedDescription)
        }
    }

    func toggleCollapse(term: String) {
        if collapsedTerms.contains(term) {
            collapsedTerms.remove(term)
        } else {
            collapsedTerms.insert(term)
        }
    }

    func isCollapsed(term: String) -> Bool {
        collapsedTerms.contains(term)
    }

    private func applyDefaultCollapseRule() {
        let terms = Set(report.courses.map(\.term))
        let latest = terms.max(by: AcademicTerm.precedes)
        guard let latest else { return }
        guard collapsedTerms.isEmpty else {
            collapsedTerms = collapsedTerms.intersection(terms)
            return
        }
        collapsedTerms = terms.filter { $0 != latest }
    }
}

extension View {
    /// Scores are fetched by their page alone, so the app's own refresh once the network is back
    /// leaves them as they were.
    func refreshesScoresOnceOnline(_ viewModel: ScoreViewModel, authService: AuthService) -> some View {
        onChange(of: NetworkMonitor.shared.isConnected) { _, isConnected in
            if isConnected, viewModel.failedOffline { viewModel.triggerRefresh(authService: authService, force: false) }
        }
    }
}
