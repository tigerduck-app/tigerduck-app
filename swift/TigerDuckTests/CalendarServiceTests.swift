import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
struct CalendarServiceTests {
    private static func taipeiDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        TaipeiTime.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test("ICS dates are read in the Gregorian calendar whatever the device calendar")
    func formattersIgnoreTheDeviceCalendar() {
        for formatter in [ICSFormat.dateTime, ICSFormat.utcDateTime] {
            #expect(formatter.calendar.identifier == .gregorian)
            #expect(formatter.locale.identifier == "en_US_POSIX")
        }
    }

    private nonisolated static func answer(_ events: String) -> SettingsAPIStub.StubResponse {
        .init(statusCode: 200, body: Data(#"{"academic_year": 115, "events": [\#(events)]}"#.utf8))
    }

    private func fetch(_ answer: SettingsAPIStub.StubResponse) async -> [SDCalendarEvent]? {
        let base = SettingsAPIStub.uniqueBaseURL()
        let url = base.appendingPathComponent("calendar/school-events")
        SettingsAPIStub.enqueue(answer, for: url)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let auth = BackendAuth.signedIn { "Bearer session" }
        let events = await CalendarService.schoolEvents(
            for: testSignIn, from: BackendClient(baseURL: { base }, session: URLSession(configuration: config), auth: auth)
        )
        let sent = SettingsAPIStub.requests(for: url)
        #expect(sent.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer session"])
        return events
    }

    @Test("the school's events come as one row per day, in Taipei days")
    func oneRowPerDay() async throws {
        let events = try #require(await fetch(Self.answer("""
        {"id": "opening", "title": "開學", "start": "2026-09-07", "end": "2026-09-07"},
        {"id": "midterm", "title": "期中考試", "start": "2026-11-02", "end": "2026-11-04"}
        """)))
        #expect(events.allSatisfy { $0.source == .school })
        #expect(events.map(\.title) == ["開學", "期中考試", "期中考試", "期中考試"])
        #expect(events.map(\.eventId) == ["opening", "midterm-2026-11-02", "midterm-2026-11-03", "midterm-2026-11-04"])
        #expect(events.map(\.date) == [
            Self.taipeiDate(2026, 9, 7), Self.taipeiDate(2026, 11, 2), Self.taipeiDate(2026, 11, 3), Self.taipeiDate(2026, 11, 4),
        ])
    }

    @Test("a failed or empty answer gives nothing to replace the kept events with", arguments: [
        SettingsAPIStub.StubResponse(statusCode: 404, body: Data(#"{"error": "school_events_not_found"}"#.utf8)),
        .init(statusCode: 200, body: Data("<html>Service Unavailable</html>".utf8)),
        .noReply,
        answer(""),
    ])
    func failuresGiveNil(_ answer: SettingsAPIStub.StubResponse) async {
        #expect(await fetch(answer) == nil)
    }
}
