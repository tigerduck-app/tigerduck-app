import Defaults
import Foundation
import Observation
import Testing
@testable import TigerDuck

@Suite(.serialized)
@MainActor
struct ClassTablePeriodVisibilityTests {
    @Test func flippingTheToggle_widensTheGridWithoutAReload() async throws {
        try await withExclusiveRealDefaults {
            let display = HeldScheduleDisplay()
            defer { display.restore() }

            display.set(.allPeriods, false)
            let viewModel = ClassTableViewModel()
            #expect(viewModel.grid.activePeriods(withClubs: false).map(\.id) == AppConstants.Periods.defaultVisible)

            display.set(.allPeriods, true)

            try await waitUntil { viewModel.grid.showsAllPeriods }
            #expect(viewModel.grid.activePeriods(withClubs: false).map(\.id) == AppConstants.Periods.chronologicalOrder)
        }
    }

    @Test func flippingTheToggle_clearsTheCellRoleCache() async throws {
        try await withExclusiveRealDefaults {
            let display = HeldScheduleDisplay()
            defer { display.restore() }

            display.set(.allPeriods, false)
            let viewModel = ClassTableViewModel()
            _ = viewModel.grid.cellRole(weekday: 1, periodIndex: 0, withClubs: false)
            #expect(!viewModel.grid.cellRoleCache.isEmpty)

            display.set(.allPeriods, true)

            try await waitUntil { viewModel.grid.cellRoleCache.isEmpty }
        }
    }

    /// Set from `withObservationTracking`'s `onChange`, which is `@Sendable`.
    private final class Flag: @unchecked Sendable {
        var raised = false
    }

    @Test func fillingTheCellRoleCache_doesNotRedrawTheGrid() {
        let viewModel = ClassTableViewModel()
        let redrawn = Flag()
        withObservationTracking {
            _ = viewModel.grid.cellRole(weekday: 1, periodIndex: 0, withClubs: false)
        } onChange: {
            redrawn.raised = true
        }

        _ = viewModel.grid.cellRole(weekday: 2, periodIndex: 0, withClubs: false)

        #expect(!redrawn.raised)
    }
}
