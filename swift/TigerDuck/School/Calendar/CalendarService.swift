import Foundation
import TigerDuckCore

/// The calendar the school publishes for people to read, which the backend takes from its .ics file.
enum CalendarService {
    private nonisolated struct Answer: Decodable, Sendable {
        /// `start` and `end` are Taipei days as `yyyy-MM-dd`, both included.
        struct Event: Decodable, Sendable {
            let id: String
            let title: String
            let start: String
            let end: String
        }

        let events: [Event]
    }

    /// This academic year's events, one for each day; nil when nothing came to replace the kept ones.
    static func schoolEvents(
        for signIn: SignIn, from client: BackendClient = BackendClient(auth: .account)
    ) async -> [SDCalendarEvent]? {
        let request = BackendRequest("GET", "calendar", "school-events").sent(for: signIn)
        do {
            let answer = try await client.send(request, as: Answer.self)
            let events = answer.events.flatMap(days(of:))
            return events.isEmpty ? nil : events
        } catch PushAPIError.notSignedIn {
            return nil
        } catch {
            AppLogger.captureError(error, context: ["service": "schoolEvents"])
            return nil
        }
    }

    private static func days(of event: Answer.Event) -> [SDCalendarEvent] {
        guard let first = TaipeiTime.day(fromKey: event.start), let last = TaipeiTime.day(fromKey: event.end) else { return [] }
        let days = sequence(first: first) { TaipeiTime.calendar.date(byAdding: .day, value: 1, to: $0) }.prefix { $0 <= last }
        return days.map { day in
            SDCalendarEvent(
                eventId: first == last ? event.id : "\(event.id)-\(TaipeiTime.dayKey(for: day))",
                title: event.title, date: day, source: .school
            )
        }
    }
}
