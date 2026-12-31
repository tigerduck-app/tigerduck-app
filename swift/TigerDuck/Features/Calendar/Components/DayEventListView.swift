import SwiftUI

struct DayEventListView: View {
    let date: Date
    let events: [AssignmentStore.CalendarEvent]
    var assignment: (AssignmentStore.CalendarEvent) -> AssignmentStore.Assignment? = { _ in nil }
    var onOpen: (AssignmentStore.Assignment) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            Text(date.dayLabel())
                .accessibilityLabel(date.dayLabel(spoken: true))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)

            if events.isEmpty {
                EmptyStateView(icon: "calendar.badge.checkmark", title: String(localized: "calendar_no_events_today"))
                    .frame(height: 120)
            } else {
                ForEach(events, id: \.eventId) { event in
                    if let assignment = assignment(event) {
                        Button { onOpen(assignment) } label: {
                            EventRowView(event: event, showsDisclosure: true)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    } else {
                        EventRowView(event: event)
                    }
                }
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            }
        }
    }
}
