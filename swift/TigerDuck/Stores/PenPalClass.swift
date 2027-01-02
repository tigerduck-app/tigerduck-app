import SwiftUI
import TigerDuckCore

/// The class a pen pal is in, or else their next one today.
struct PenPalClass {
    let slot: CourseTimeSlot
    let color: Color
    let progress: Double?

    init?(of person: ImportedPerson, at now: Date) {
        let term = SchoolTerms.ofClasses
        guard let quietDays = SchoolCalendar.term(term, ownTable: false)?.quietDays else { return nil }
        self.init(courses: person.courses(in: term), at: now, isClassDay: quietDays.isClassDay)
    }

    init?(courses: [SDCourse], at now: Date, isClassDay: (Date) -> Bool, changes: CourseChanges = .cached) {
        let slots = CourseTimeSlot.meetingSlots(from: courses, on: now, isClassDay: isClassDay, changes: changes)
        guard let slot = slots.first(where: { $0.end > now }) else { return nil }
        self.slot = slot
        color = slot.course(in: courses)?.color ?? slot.color
        progress = slot.start > now ? nil : now.timeIntervalSince(slot.start) / slot.end.timeIntervalSince(slot.start)
    }

    var time: String { TimeRange.text(from: TaipeiTime.minuteOfDay(slot.start), to: TaipeiTime.minuteOfDay(slot.end)) }
    var spokenTime: String { TimeRange.spoken(from: TaipeiTime.minuteOfDay(slot.start), to: TaipeiTime.minuteOfDay(slot.end)) }
}
