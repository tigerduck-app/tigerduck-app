import Foundation
import Observation
#if os(iOS)
import UIKit
#endif

/// What the notifications page lists. Read marks stay on this device; Moodle's are left alone.
@Observable
final class InboxStore: AccountScoped {
    #if os(iOS)
    static let shared = InboxStore(tell: InboxNotifier.notify)
    #else
    static let shared = InboxStore()
    #endif

    @ObservationIgnored private let files: InboxFiles
    @ObservationIgnored private let tell: (_ news: [InboxItem]) -> Void
    private var stored: InboxDocument?
    @ObservationIgnored private var holds = 0

    init(folders: CacheFolders = .app, tell: @escaping (_ news: [InboxItem]) -> Void = { _ in }) {
        files = InboxFiles(folders: folders)
        self.tell = tell
        stored = files.load()
    }

    var document: InboxDocument { stored ?? InboxDocument() }
    var items: [InboxItem] { document.items }
    var hasUnread: Bool { items.contains { !$0.isRead } }

    static func forgetAccount(in storage: AccountStorage) {
        shared.stored = InboxDocument()
    }

    /// Reads the list a locked phone kept shut when the app started.
    func loadIfUnread() {
        if stored == nil { stored = files.load() }
    }

    func update(for signIn: SignIn, _ change: (inout InboxDocument) -> Void) {
        guard signIn.isCurrent, let current = stored ?? files.load() else { return }
        var changed = current
        change(&changed)
        guard stored == nil || changed != current else { return }
        stored = changed
        files.save(changed)
    }

    private func list(for signIn: SignIn, _ change: (inout InboxDocument) -> [InboxItem]) {
        update(for: signIn) { document in
            let news = change(&document)
            document.untold.formUnion(news.map(\.id))
        }
        tellNews()
    }

    /// Keeps news back until as many `releaseNews()` followed, so refreshes that overlap tell theirs once.
    func holdNews() { holds += 1 }

    /// News not told here waits for the next refresh.
    func releaseNews(tells: Bool = true) {
        holds -= 1
        if tells { tellNews() }
    }

    private func tellNews() {
        guard holds == 0, var document = stored, !document.untold.isEmpty else { return }
        let news = document.items.filter { document.untold.contains($0.id) && !$0.isRead }
        document.untold = []
        stored = document
        files.save(document)
        if !news.isEmpty { tell(news) }
    }

    func setRead(_ isRead: Bool, for signIn: SignIn, where matches: (InboxItem) -> Bool) {
        update(for: signIn) { $0.setRead(isRead, where: matches) }
    }

    /// Lists a round's new assignments. One with nothing left to do, such as one of an ignored
    /// course, comes read.
    func note(_ assignments: [SDAssignment], records: [MoodleAssignmentRecord], now: Date = Date(), for signIn: SignIn) {
        let assignments = Dictionary(assignments.map { ($0.assignmentId, $0) }, uniquingKeysWith: { first, _ in first })
        note(records, now: now, for: signIn) { record in
            assignments[String(record.assignId)].map {
                (InboxItem.Course($0, moodleId: record.courseId), $0.isCompleted || $0.isArchived || $0.isPastDue(now: now))
            }
        }
    }

    /// Lists the new assignments of `document.courses`, with nothing known of what was handed in.
    func note(_ records: [MoodleAssignmentRecord], now: Date = Date(), for signIn: SignIn) {
        let known = document
        note(records, now: now, for: signIn) { record in
            known.courses[record.courseId].map {
                ($0, known.ignoredCourses.contains($0.courseNo) || record.dueDate.map { $0 < now } ?? false)
            }
        }
    }

    private func note(
        _ records: [MoodleAssignmentRecord], now: Date, for signIn: SignIn,
        about: (MoodleAssignmentRecord) -> (course: InboxItem.Course, isRead: Bool)?
    ) {
        list(for: signIn) { document in
            document.take(records, from: .assignments, now: now, key: { String($0.assignId) }) { record, lastRead in
                about(record).map {
                    InboxItem(
                        content: .assignment(id: record.assignId, cmId: record.cmId), title: record.name.decodingHTMLEntities(),
                        course: $0.course, date: Self.date(of: record, lastRead: lastRead, now: now), isRead: $0.isRead
                    )
                }
            }
        }
    }

    func note(courses: [MoodleEnrolledCourse], for signIn: SignIn) {
        guard Self.canReadChoices else { return }
        update(for: signIn) { document in
            document.courses = Dictionary(courses.map { ($0.id, InboxItem.Course($0)) }, uniquingKeysWith: { first, _ in first })
        }
        keepChoices(for: signIn)
    }

    /// Copies what the student chose for the term's courses to where a locked phone can read it.
    func keepChoices(for signIn: SignIn) {
        guard Self.canReadChoices else { return }
        keepChoices(
            marks: AssignmentStore.shared.assignmentMarks(semester: SchoolTerms.ofClasses),
            customNames: CourseStore.shared.loadCourseCustomNamesFlat(), for: signIn
        )
    }

    private static var canReadChoices: Bool {
        #if os(iOS)
        UIApplication.shared.isProtectedDataAvailable
        #else
        true
        #endif
    }

    func keepChoices(marks: AssignmentMarks, customNames: [String: String], for signIn: SignIn) {
        update(for: signIn) { document in
            guard !document.courses.isEmpty else { return }
            document.ignoredCourses = Set(document.courses.values.map(\.courseNo).filter { marks.ignores(courseNo: $0) })
            document.customNames = customNames
        }
    }

    /// Moodle tells when an assignment was last changed, not when students could first see it.
    private static func date(of record: MoodleAssignmentRecord, lastRead: Date?, now: Date) -> Date {
        guard let modified = record.modified, modified > lastRead ?? .distantPast else { return now }
        return min(modified, now)
    }

    /// Lists the grades the school gave since the last report, which tells no dates. `replaced` is
    /// the report this device kept, for a list that has read none yet.
    func note(_ report: ScoreReport, replacing replaced: ScoreReport? = nil, now: Date = Date(), for signIn: SignIn) {
        guard !report.courses.isEmpty else { return }
        if document.lastRead(of: .grades) == nil, let replaced { note(replaced, now: now, for: signIn) }
        let graded = report.courses.filter { $0.status == .graded || $0.status == .passed }
        let key = { (course: CourseGrade) in "\(course.manualGradeKey)-\(course.grade)" }
        let given = Set(graded.map(key))
        list(for: signIn) { document in
            document.forget(from: .grades) { seen in
                !given.contains(seen) && graded.contains { seen.hasPrefix("\($0.manualGradeKey)-") }
            }
            return document.take(graded, from: .grades, now: now, key: key) { course, lastRead in
                lastRead == nil ? nil : InboxItem(course, date: now)
            }
        }
    }

    /// Lists the pen pal requests that wait for an answer and drops the others. A push told of each
    /// one already, so none is news to tell here.
    func note(_ received: [PenPalAPI.Requests.Received], now: Date = Date(), for signIn: SignIn) {
        let waiting = received.filter { !$0.withdrawn }
        let ids = Set(waiting.map(\.id))
        update(for: signIn) { document in
            document.remove { if case .penPalRequest(let id) = $0.content { !ids.contains(id) } else { false } }
            document.take(waiting, from: .penPalRequests, now: now, firstIsNews: true, key: \.id.uuidString) { request, _ in
                InboxItem(request)
            }
        }
    }

    /// Lists the pairings another student's step made, and drops those of pen pals no longer there.
    func note(penPals people: [ImportedPerson], now: Date = Date(), for signIn: SignIn) {
        let penPals = people.filter { $0.penPal != nil }
        let ids = Set(penPals.map(\.id))
        update(for: signIn) { document in
            document.remove { if case .penPalPaired(let id) = $0.content { !ids.contains(id) } else { false } }
            document.take(penPals, from: .penPals, now: now, key: \.id.uuidString) { person, _ in InboxItem(paired: person) }
        }
    }

    /// Lists `notifications` but the posts of forums that are not a course's announcements.
    func note(
        _ notifications: [MoodleNotification], courses: [Int: InboxItem.Course], isNewsForum: [Int: Bool],
        now: Date = Date(), for signIn: SignIn
    ) {
        list(for: signIn) { document in
            document.isNewsForum.merge(isNewsForum) { _, new in new }
            let forums = document.isNewsForum
            return document.take(notifications, from: .moodleNotifications, now: now, key: \.key) { notification, _ in
                guard let courseId = notification.courseId, let content = notification.inboxContent(isNewsForum: forums)
                else { return nil }
                return InboxItem(
                    content: content, title: notification.name,
                    course: courses[courseId] ?? InboxItem.Course(moodleId: courseId, courseNo: "", name: ""),
                    date: notification.date, isRead: notification.isRead
                )
            }
        }
    }
}

extension InboxItem {
    init(_ request: PenPalAPI.Requests.Received) {
        let student = request.student
        self.init(
            content: .penPalRequest(id: request.id),
            title: String(format: String(localized: "notification_pen_pal_request"), student.name ?? student.studentId),
            detail: student.studentId, date: request.receivedAt
        )
    }

    /// Nil unless another student's step made the pairing.
    init?(paired person: ImportedPerson) {
        guard let penPal = person.penPal, penPal.pairedByMe == false else { return nil }
        self.init(
            content: .penPalPaired(id: person.id),
            title: String(format: String(localized: "notification_pen_pal_paired"), penPal.name ?? person.nickname),
            detail: person.studentId, date: penPal.pairedAt
        )
    }

    init(_ grade: CourseGrade, date: Date) {
        self.init(
            content: .termGrade(term: grade.term, courseNo: grade.code), title: grade.name, detail: grade.finalGrade, date: date
        )
    }
}

extension MoodleNotification {
    var key: String { String(id) }

    func inboxContent(isNewsForum: [Int: Bool]) -> InboxItem.Content? {
        switch subject {
        case .graded(let assignmentId, let cmId): .graded(assignmentId: assignmentId, cmId: cmId)
        case .discussion(let id, let forumId): isNewsForum[forumId] == true ? .announcement(discussionId: id) : nil
        }
    }
}

extension InboxItem.Course {
    init(_ assignment: SDAssignment, moodleId: Int) {
        let held = assignment.semester.flatMap { CourseRoster.held(assignment.courseNo, semester: $0) }
        self.init(moodleId: moodleId, courseNo: assignment.courseNo, name: assignment.displayCourseName(matching: held))
    }

    init(_ course: MoodleEnrolledCourse) {
        let table = course.semester.isEmpty ? nil : CourseStore.shared.loadCourses(semester: course.semester)
            + CourseStore.shared.loadUserAddedCourses(semester: course.semester)
        let listing = MoodleCommonCourse.listing(course, inTermOf: table)
        self.init(moodleId: course.id, courseNo: listing.courseNo ?? "", name: listing.name.decodingHTMLEntities())
    }
}
