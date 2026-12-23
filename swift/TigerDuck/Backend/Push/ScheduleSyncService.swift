import Foundation
import os
import TigerDuckCore
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class ScheduleSyncService {
    struct Inputs {
        let courses: [SDCourse]
        let assignments: [SDAssignment]
        let accentHex: Int
        let classPreparingLeadTime: TimeInterval
        let assignmentLeadTime: TimeInterval
        let showClassPreparing: Bool
        let showInClass: Bool
        let showAssignmentScenario: Bool
        let liveActivityAvailable: Bool
        let term: String
        var nextTerm: (code: String, courses: [SDCourse])?
        var calendar: AcademicCalendar = .empty
        var optedInHolidayIDs: Set<Int> = []
        var accentGradient: AccentGradient?
    }

    private let identity: PushIdentity
    private let apiClient: PushAPIClient
    private let signIns: SignInSeries
    private let ledger: SendLedger
    private let horizonSeconds: TimeInterval
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Push.Sync")

    private var inflight: Task<Void, Never>?
    private var pendingRequest: Task<Void, Never>?

    static let horizon: TimeInterval = 48 * 3600

    init(
        identity: PushIdentity,
        apiClient: PushAPIClient,
        signIns: SignInSeries,
        ledger: SendLedger? = nil,
        horizonHours: Double = ScheduleSyncService.horizon / 3600
    ) {
        self.identity = identity
        self.apiClient = apiClient
        self.signIns = signIns
        self.ledger = ledger ?? SendLedger()
        self.horizonSeconds = horizonHours * 3600
    }

    /// Builds the list once the one before it is out, so it holds nothing a switch turned off
    /// meanwhile, and sends it only while the sign-in it was asked for in is current.
    func sync(building build: @escaping @MainActor () -> Inputs) {
        let signIn = signIns.currentSignIn
        let previous = inflight
        inflight = Task { [apiClient, ledger, logger, horizonSeconds] in
            await previous?.value
            guard signIn.isCurrent else { return }
            let now = AppClock.now()
            let events = Self.buildEvents(inputs: build(), now: now, horizonEnd: now.addingTimeInterval(horizonSeconds))
            let request = PushAPI.ScheduleSyncRequest(events: events)
            let fingerprint = SendLedger.fingerprint(of: request)
            do {
                let outcome = try await ledger.send(
                    SendLedger.Channel.schedule, fingerprint: fingerprint, resend: .never
                ) {
                    let response = try await apiClient.syncSchedule(request, for: signIn)
                    logger.info(
                        "sync ok pending=\(response.pending, privacy: .public) replaced=\(response.replaced, privacy: .public)"
                    )
                }
                if outcome == .skipped { logger.info("sync skipped, list unchanged") }
            } catch {
                logger.error("sync failed: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    @MainActor
    static func buildEvents(
        inputs: Inputs,
        now: Date,
        horizonEnd: Date,
        timelineResolver: CourseTimelineResolver? = nil
    ) -> [PushAPI.ScheduleEvent] {
        guard inputs.liveActivityAvailable else { return [] }

        func tinted(_ snapshot: LiveActivitySnapshot) -> LiveActivitySnapshot {
            var snapshot = snapshot
            snapshot.accentGradient = inputs.accentGradient
            return snapshot
        }

        var events: [PushAPI.ScheduleEvent] = []

        let resolver = timelineResolver ?? CourseTimelineResolver()
        let terms = [(code: inputs.term, courses: inputs.courses)] + (inputs.nextTerm.map { [$0] } ?? [])
        let futureSlots = terms
            .flatMap { term in
                resolver.timeline(for: term.courses, around: now)
                    .filter { CourseSelectionService.semesterCode(on: $0.date, calendar: inputs.calendar) == term.code }
            }
            .filter { !$0.isSkippedOrCancelled }
            .filter { inputs.calendar.isClassDay($0.date, optedIn: inputs.optedInHolidayIDs) }
            .filter { $0.start >= now && $0.start <= horizonEnd }

        for slot in futureSlots {
            if inputs.showClassPreparing {
                let fireAt = leadTimeFireAt(
                    desired: slot.start.addingTimeInterval(-inputs.classPreparingLeadTime),
                    event: slot.start,
                    now: now
                )
                if let fireAt {
                    let snapshot = LiveActivityScenarioResolver.classPreparingSnapshot(
                        slot: slot,
                        accentHex: inputs.accentHex
                    )
                    events.append(PushAPI.ScheduleEvent(
                        sourceId: snapshot.sourceId,
                        scenario: .classPreparing,
                        fireAt: AppClock.realTime(forApp: fireAt),
                        snapshot: tinted(snapshot)
                    ))
                }
            }

            if inputs.showInClass {
                let snapshot = LiveActivityScenarioResolver.inClassSnapshot(
                    slot: slot,
                    now: slot.start,
                    accentHex: inputs.accentHex
                )
                events.append(PushAPI.ScheduleEvent(
                    sourceId: snapshot.sourceId,
                    scenario: .inClass,
                    fireAt: AppClock.realTime(forApp: slot.start),
                    snapshot: tinted(snapshot)
                ))
            }
        }

        if inputs.showAssignmentScenario {
            for assignment in inputs.assignments where LiveActivityScenarioResolver.isOutstanding(assignment) {
                guard let due = assignment.dueDate, due > now, due <= horizonEnd,
                      let fireAt = leadTimeFireAt(
                        desired: due.addingTimeInterval(-inputs.assignmentLeadTime), event: due, now: now
                      ) else { continue }
                let snapshot = LiveActivityScenarioResolver.assignmentSnapshot(
                    assignment: assignment,
                    courses: inputs.courses,
                    leadTime: inputs.assignmentLeadTime,
                    accentHex: inputs.accentHex
                )
                events.append(PushAPI.ScheduleEvent(
                    sourceId: snapshot.sourceId,
                    scenario: .assignmentUrgent,
                    fireAt: AppClock.realTime(forApp: fireAt),
                    snapshot: tinted(snapshot)
                ))
            }
        }

        return events
    }

    private static func leadTimeFireAt(
        desired: Date,
        event: Date,
        now: Date
    ) -> Date? {
        if desired > now {
            return desired
        }
        if event > now.addingTimeInterval(60) {
            return now.addingTimeInterval(5)
        }
        return nil
    }

    func awaitInflight() async {
        await inflight?.value
    }

    /// Sends the list `debounce` after the last request, unless the app is in the background or
    /// signed out by then.
    func request(after debounce: Duration, inputsBuilder: @escaping @MainActor () -> Inputs) {
        pendingRequest?.cancel()
        pendingRequest = Task { @MainActor [weak self] in
            try? await AppClock.sleep(until: ContinuousClock.now + debounce)
            guard !Task.isCancelled else { return }
            #if os(iOS)
            guard UIApplication.shared.applicationState != .background else { return }
            #endif
            guard await self?.apiClient.hasAuthSession() == true else { return }
            self?.sync(building: inputsBuilder)
        }
    }

    func cancelRequest() async {
        pendingRequest?.cancel()
        await pendingRequest?.value
    }

    func resendScheduleOnNextSync() {
        ledger.forget(SendLedger.Channel.schedule)
    }
}

#if os(iOS)
extension ScheduleSyncService.Inputs {
    init(
        now: Date,
        courses: (_ term: String) -> [SDCourse],
        assignments: [SDAssignment],
        preferences: LiveActivityPreferencesStore,
        policy: SyncPolicy,
        accentHex: Int,
        accentGradient: AccentGradient? = nil,
        calendar: AcademicCalendar,
        optedInHolidayIDs: Set<Int>
    ) {
        let term = CourseSelectionService.semesterCode(on: now, calendar: calendar)
        self.init(
            courses: courses(term),
            assignments: assignments,
            accentHex: accentHex,
            classPreparingLeadTime: preferences.classPreparingLeadTime,
            assignmentLeadTime: preferences.assignmentLiveActivityLeadTime,
            showClassPreparing: preferences.showClassPreparingScenario,
            showInClass: preferences.showInClassScenario,
            showAssignmentScenario: preferences.showAssignmentScenario && policy.uploadsAssignments,
            liveActivityAvailable: effectiveLiveActivityEnabled(
                isLiveActivityEnabled: preferences.isLiveActivityEnabled,
                syncsCourses: policy.uploadsCourses
            ),
            term: term,
            calendar: calendar,
            optedInHolidayIDs: optedInHolidayIDs
        )
        self.accentGradient = accentGradient
        let later = CourseSelectionService.semesterCode(on: now.addingTimeInterval(ScheduleSyncService.horizon), calendar: calendar)
        if later != term { nextTerm = (later, courses(later)) }
    }
}
#endif
