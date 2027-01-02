#if os(iOS)
import SwiftUI
import TigerDuckCore

struct MoodleAssignmentView: View {
    let store: MoodleCourseStore
    let entry: MoodleCourseAssignments.Entry
    let courseName: String
    let policy: VisualStylePolicy
    let accent: Color
    var openCourse: (() -> Void)?
    var opensAtGrade = false
    var noteSleep: @Sendable (Duration) async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + $0) }

    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var openedId: Int?
    @State private var files = MoodleFileOpener()
    @State private var didOpenAtGrade = false

    private var record: MoodleAssignmentRecord { entry.record }

    var body: some View {
        let feed = store.assignments.submission(of: record)
        let submission = feed.value
        let isSubmitted = MoodleAssignmentDetails.isSubmitted(record: record, listed: entry.listed, submission: submission)
        let due = MoodleAssignmentDetails.due(of: entry, submission: submission)
        let description = MoodleAssignmentDetails.markdown(ofHTML: record.intro)
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xl) {
                    header
                    MoodleAssignmentSummaryCard(
                        due: due, isSubmitted: isSubmitted, group: submission?.groupName, policy: policy, accent: accent
                    )
                    if !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        section(String(localized: "assignment_detail_description")) {
                            MoodleAssignmentMarkdown(text: description, accent: accent, files: files)
                        }
                    }
                    if !record.introAttachments.isEmpty {
                        section(String(localized: "school_mail_attachments")) {
                            MoodleAssignmentFileRows(
                                refs: record.introAttachments.map { MoodleFileRef(file: $0, owner: .module(record.cmId)) },
                                store: store, files: files, openOnMoodle: openOnMoodle
                            )
                            .presetCard(policy: policy)
                        }
                    }
                    if !record.noSubmissions {
                        Divider()
                        MoodleAssignmentSubmissionSection(
                            store: store, record: record, feed: feed,
                            badge: MoodleAssignmentDetails.badge(
                                isSubmitted: isSubmitted,
                                submittedAt: MoodleAssignmentDetails.submittedAt(of: entry.listed, submission: submission),
                                due: due
                            ),
                            policy: policy, accent: accent, files: files, openOnMoodle: openOnMoodle
                        )
                    }
                    if let grade = MoodleAssignmentDetails.shownGrade(
                        of: submission, report: store.grades.value?.assignmentGrade(cmId: record.cmId)
                    ) {
                        MoodleAssignmentGradeSection(grade: grade, policy: policy, accent: accent, files: files)
                            .padding(.top, TigerDuckTheme.Spacing.sm)
                            .id(Self.gradeID)
                            .onAppear { openAtGrade(scroll) }
                    }
                }
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.top, TigerDuckTheme.Spacing.xxl)
                .padding(.bottom, TigerDuckTheme.Spacing.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.backgroundPrimary)
        .safeAreaInset(edge: .bottom) {
            if !record.noSubmissions { submitButton }
        }
        .moodleRefreshFailureNote(feed, hasContent: submission != nil, sleep: noteSleep)
        .moodleArticleChrome()
        .task(id: record.assignId) {
            guard openedId != record.assignId else { return }
            openedId = record.assignId
            if let signIn = app?.authService.session.currentSignIn {
                InboxStore.shared.setRead(true, for: signIn) { $0.assignmentId == record.assignId }
            }
            await store.assignments.refreshSubmission(of: record)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await store.assignments.refreshSubmission(of: record) }
        }
        .moodleFilePresentation(files)
    }

    private static let gradeID = "grade"

    private func openAtGrade(_ scroll: ScrollViewProxy) {
        guard opensAtGrade, !didOpenAtGrade else { return }
        didOpenAtGrade = true
        // The page is laid out with the grade once the update that added it has finished.
        DispatchQueue.main.async { scroll.scrollTo(Self.gradeID, anchor: .top) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            if let openCourse {
                Button(action: openCourse) { courseLabel.contentShape(.rect.inset(by: -TigerDuckTheme.Spacing.md)) }
                    .buttonStyle(.plain)
            } else {
                courseLabel
            }
            Text(entry.title)
                .font(TigerDuckTheme.Typography.title)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHeading(.h1)
        }
    }

    private var courseLabel: some View {
        Text(courseName)
            .font(.subheadline)
            .foregroundStyle(Color.textSecondary)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            MoodleAssignmentSectionTitle(title: title)
            content()
        }
    }

    private var submitButton: some View {
        PrimaryButton(title: String(localized: "assignment_detail_submit_on_moodle"), action: openOnMoodle)
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.bottom, TigerDuckTheme.Spacing.sm)
    }

    private func openOnMoodle() {
        files.forgetPendingOpen()
        Task { await openURL(MoodlePage.module("assign", cmid: record.cmId)) }
    }
}

struct MoodleAssignmentPage: Hashable {
    let entry: MoodleCourseAssignments.Entry
    let store: MoodleCourseStore
    let courseName: String
    var course: OpenedCourse?
    var opensAtGrade = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry && lhs.store === rhs.store && lhs.courseName == rhs.courseName
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(entry)
        hasher.combine(ObjectIdentifier(store))
        hasher.combine(courseName)
    }

    static func open(
        _ assignment: AssignmentStore.Assignment, atGrade: Bool = false, authService: AuthService, openURL: OpenURLAction,
        show: (MoodleAssignmentPage) -> Void
    ) {
        if let context = MoodleCacheContext.signedIn(authService, for: authService.session.currentSignIn),
           let store = MoodleCourseStore.forAssignment(assignment.assignmentId, context: context),
           let entry = store.assignments.entry(for: assignment) {
            let course = assignment.courseNo.isEmpty ? nil : OpenedCourse(
                assignment.courseNo, named: assignment.displayCourseName(matching: nil),
                in: assignment.semester ?? SchoolTerms.ofClasses
            )
            show(MoodleAssignmentPage(
                entry: entry, store: store, courseName: assignment.displayCourseName(matching: course?.course), course: course,
                opensAtGrade: atGrade
            ))
        } else {
            Task { await openURL(assignment) }
        }
    }
}

extension View {
    func moodleAssignmentDestination(
        _ page: Binding<MoodleAssignmentPage?>, signIn: SignIn, preferences: AppPreferences
    ) -> some View {
        modifier(MoodleAssignmentDestination(page: page, signIn: signIn, preferences: preferences))
    }
}

private struct MoodleAssignmentDestination: ViewModifier {
    @Binding var page: MoodleAssignmentPage?
    let signIn: SignIn
    let preferences: AppPreferences
    @State private var openedCourse: OpenedCourse?

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $page) { page in
                MoodleAssignmentView(
                    store: page.store, entry: page.entry, courseName: page.courseName,
                    policy: preferences.visualStylePolicy, accent: preferences.accentColor,
                    openCourse: page.course.map { course in { openedCourse = course } }, opensAtGrade: page.opensAtGrade
                )
                .moodleLinkOpening()
                .courseDetailSheet($openedCourse)
            }
            .onChange(of: signIn) { page = nil }
            .onChange(of: page) { openedCourse = nil }
    }
}
#endif
