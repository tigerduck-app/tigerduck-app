import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct LiveActivitySyncGateTests {

    private static let now = Date(timeIntervalSince1970: 1_757_500_000)

    private static func urgentAssignment() -> SDAssignment {
        SDAssignment(
            assignmentId: "a1",
            courseNo: "CS101",
            courseName: "Test Course",
            title: "Homework",
            dueDate: now.addingTimeInterval(3600)
        )
    }

    @Test("the effective rule is both switches ANDed — all four combinations")
    func allFourCombinations() {
        #expect(effectiveLiveActivityEnabled(isLiveActivityEnabled: true, syncsCourses: true) == true)
        #expect(effectiveLiveActivityEnabled(isLiveActivityEnabled: true, syncsCourses: false) == false)
        #expect(effectiveLiveActivityEnabled(isLiveActivityEnabled: false, syncsCourses: true) == false)
        #expect(effectiveLiveActivityEnabled(isLiveActivityEnabled: false, syncsCourses: false) == false)
    }

    @Test("nothing starts while course sync is off, even when a scenario would otherwise qualify")
    func nothingStartsWhileCourseSyncIsOff() async {
        await NotificationSettingsFixtures.withStore { store in
            store.isLiveActivityEnabled = true
            let resolver = LiveActivityScenarioResolver()

            let whileOn = resolver.resolve(
                courses: [],
                assignments: [Self.urgentAssignment()],
                preferences: store,
                syncsCourses: true,
                accentHex: 0,
                now: Self.now
            )
            #expect(whileOn != nil)

            let whileOff = resolver.resolve(
                courses: [],
                assignments: [Self.urgentAssignment()],
                preferences: store,
                syncsCourses: false,
                accentHex: 0,
                now: Self.now
            )
            #expect(whileOff == nil)
        }
    }

    @Test("with assignments not synced, no assignment countdown starts and a class still does")
    func assignmentsStopAlone() async throws {
        let container = ScheduleSyncServiceTests.context()
        let course = ScheduleSyncServiceTests.makeCourse(
            courseNo: "CS401", name: "Networks", weekdayToPeriods: [2: ["3", "4"]], context: container
        )
        let now = ScheduleSyncServiceTests.tuesdayAt(10, minute: 30)
        await NotificationSettingsFixtures.withStore { store in
            store.isLiveActivityEnabled = true
            store.showAssignmentScenario = true
            store.showInClassScenario = true
            store.assignmentLiveActivityLeadTime = 8 * 3600
            let due = SDAssignment(
                assignmentId: "a4", courseNo: "CS401", courseName: "Networks", title: "Homework", dueDate: now.addingTimeInterval(3600)
            )
            func scenario(showsAssignments: Bool) -> LiveActivityScenarioKind? {
                LiveActivityScenarioResolver().resolve(
                    courses: [course], assignments: [due], preferences: store, syncsCourses: true,
                    showsAssignments: showsAssignments, accentHex: 0, now: now
                )?.scenario
            }
            #expect(scenario(showsAssignments: true) == .assignmentUrgent)
            #expect(scenario(showsAssignments: false) == .inClass)
        }
    }

    @Test("the demo account, whose sync no server can turn on, starts its activities on the device")
    func theDemoStartsWithSyncOff() async {
        #expect(effectiveLiveActivityEnabled(isLiveActivityEnabled: true, syncsCourses: false, isDemo: true))
        #expect(!effectiveLiveActivityEnabled(isLiveActivityEnabled: false, syncsCourses: false, isDemo: true))
        await NotificationSettingsFixtures.withStore { store in
            store.isLiveActivityEnabled = true
            let demo = LiveActivityScenarioResolver().resolve(
                courses: [],
                assignments: [Self.urgentAssignment()],
                preferences: store,
                syncsCourses: false,
                isDemo: true,
                accentHex: 0,
                now: Self.now
            )
            #expect(demo != nil)
        }
    }
}
