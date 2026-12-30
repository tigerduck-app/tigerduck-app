import Foundation
import Observation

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
    @ObservationIgnored private var untold: Set<InboxItem.ID> = []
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
        shared.untold = []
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
        update(for: signIn) { untold.formUnion(change(&$0).map(\.id)) }
        tellNews()
    }

    /// Keeps news back until as many `releaseNews()` followed, so refreshes that overlap tell theirs once.
    func holdNews() { holds += 1 }

    func releaseNews() {
        holds -= 1
        tellNews()
    }

    private func tellNews() {
        guard holds == 0, !untold.isEmpty else { return }
        let news = items.filter { untold.contains($0.id) && !$0.isRead }
        untold = []
        if !news.isEmpty { tell(news) }
    }

    func setRead(_ isRead: Bool, for signIn: SignIn, where matches: (InboxItem) -> Bool) {
        update(for: signIn) { $0.setRead(isRead, where: matches) }
    }

    /// Lists a round's new assignments. One with nothing left to do, such as one of an ignored
    /// course, comes read.
    func note(_ assignments: [SDAssignment], records: [MoodleAssignmentRecord], now: Date = Date(), for signIn: SignIn) {
        let assignments = Dictionary(assignments.map { ($0.assignmentId, $0) }, uniquingKeysWith: { first, _ in first })
        list(for: signIn) { document in
            document.take(records, from: .assignments, now: now, key: { String($0.assignId) }) { record, lastRead in
                guard let assignment = assignments[String(record.assignId)] else { return nil }
                return InboxItem(
                    content: .assignment(id: record.assignId, cmId: record.cmId), title: assignment.displayTitle,
                    course: InboxItem.Course(assignment, moodleId: record.courseId),
                    date: Self.date(of: record, lastRead: lastRead, now: now),
                    isRead: assignment.isCompleted || assignment.isArchived || assignment.isPastDue(now: now)
                )
            }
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
                lastRead == nil ? nil : InboxItem(
                    content: .termGrade(term: course.term, courseNo: course.code), title: course.name,
                    detail: course.finalGrade, date: now
                )
            }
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
