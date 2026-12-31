import Foundation
import Observation

@Observable
@MainActor
final class EmptyClassroomLoader {
    struct Reader {
        let credentials: ClassroomUsageService.Credentials
    }

    struct Read: Equatable {
        let usage: CampusUsage
        let readAt: Date
    }

    private(set) var siteStatus = ServerStatus.unknown
    private(set) var isReading = false
    private(set) var isOffline = false

    @ObservationIgnored var reader: @MainActor () -> Reader? = { nil }
    @ObservationIgnored private let service: ClassroomUsageService
    @ObservationIgnored private let daysAhead: Int
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var running: (day: Date, id: Int)?
    @ObservationIgnored private var ahead: (day: Date?, task: Task<Void, Never>)?
    @ObservationIgnored private var reads = 0

    init(service: ClassroomUsageService? = nil, daysAhead: Int = 3) {
        self.service = service ?? .shared
        self.daysAhead = daysAhead
    }

    func isReading(_ day: Date) -> Bool {
        running?.day == day
    }

    func stop(keepingAheadOf day: Date? = nil) {
        task?.cancel()
        task = nil
        running = nil
        isReading = false
        if day == nil || ahead?.day != day {
            ahead?.task.cancel()
            ahead = nil
        }
    }

    func noteSiteStatus() {
        siteStatus = service.siteStatus
    }

    func kept(on day: Date) -> Read? {
        service.keptUsage(on: day).map { Read(usage: $0.usage, readAt: $0.fetchedAt) }
    }

    /// Whether `kept` may stay on screen after a newer read of its day failed.
    func standsIn(_ kept: Read) -> Bool {
        service.standsIn(readAt: kept.readAt)
    }

    /// Reads `day` for the reader a caller got from `reader`. `finish` gets the outcome unless
    /// a newer read or a sign-out replaced this one, and `isWanted` says whether the screen
    /// still shows the day.
    func read(
        _ day: Date, isToday: Bool, force: Bool, by reader: Reader,
        isWanted: @escaping @MainActor () -> Bool,
        progress: @escaping @MainActor (CampusUsage) -> Void,
        finish: @escaping @MainActor (Result<Read, any Error>) -> Void
    ) {
        reads &+= 1
        let id = reads
        running = (day, id)
        isReading = true
        task = Task { [weak self, service] in
            let outcome: Result<Read, any Error>
            do {
                let kept = try await service.usage(
                    on: day, isToday: isToday, force: force, credentials: reader.credentials
                ) { usage in
                    guard !Task.isCancelled, isWanted() else { return }
                    progress(usage)
                }
                outcome = .success(Read(usage: kept.usage, readAt: kept.fetchedAt))
            } catch {
                outcome = .failure(error)
            }
            guard let self else { return }
            if case .failure(let error) = outcome { isOffline = TransientRetry.isOffline(error) }
            if running?.id == id {
                running = nil
                isReading = false
            }
            siteStatus = service.siteStatus
            guard !Task.isCancelled, isWanted(), reader.credentials.signIn.isCurrent else { return }
            finish(outcome)
        }
    }

    func wait() async {
        await task?.value
    }

    func readAhead(_ days: [Date], by reader: Reader, isWanted: @escaping @MainActor () -> Bool) {
        ahead?.task.cancel()
        ahead = (nil, Task { [weak self, service, daysAhead] in
            for day in days.prefix(daysAhead) {
                guard !Task.isCancelled, isWanted(), !NetworkMonitor.shared.isConstrained else { return }
                self?.ahead?.day = day
                do {
                    _ = try await service.usage(on: day, isToday: false, force: false, credentials: reader.credentials)
                } catch { return }
            }
        })
    }
}
