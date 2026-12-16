import SwiftUI

struct CourseEvaluationView: View {
    var embedded = false

    @Environment(AppEnvironment.self) private var app
    @State private var model = CourseEvaluations()
    @State private var confirming: CourseEvaluationSection?
    @State private var read = SignInBound<(id: UUID, task: Task<Bool, Never>)?>(empty: nil)
    @State private var readFailed = false
    @AccountDefault(.courseEvaluationCheck) private var evaluationCheck

    private var signIn: SignIn { app.authService.session.currentSignIn }

    var body: some View {
        if embedded {
            page
        } else {
            NavigationStack { page }
        }
    }

    private var page: some View {
        List { content }
            .listStyle(.insetGrouped)
            .navigationTitle(String(localized: "feature_course_evaluation"))
            .refreshable {
                TransientRetry.hurry()
                await load()
            }
            .task(id: signIn) { await load() }
            .toolbar { toolbar }
            .onAppear {
                model.codeRequest.show()
                CourseEvaluationReminder.screenAppeared()
            }
            .onDisappear {
                model.codeRequest.hide()
                CourseEvaluationReminder.screenDisappeared()
            }
            .navigationDestination(for: CourseEvaluationCourse.self) { course in
                CourseEvaluationFormView(course: course, list: model)
            }
            .alert(
                String(localized: "course_evaluation_fill_all"),
                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                presenting: confirming
            ) { section in
                Button(String(localized: "action_cancel"), role: .cancel) {}
                Button(String(localized: "action_send")) {
                    Task { await model.fillAll(section) }
                }
            } message: { section in
                Text(String(format: String(localized: "course_evaluation_fill_all_message"), model.fillable(in: section).count))
            }
            .alert(
                model.batchResult.map { String(format: String(localized: "course_evaluation_sent_count"), $0.sent) } ?? "",
                isPresented: Binding(get: { model.batchResult != nil }, set: { if !$0 { model.batchResult = nil } })
            ) {
                Button(String(localized: "action_ok")) {}
            } message: {
                Text(String(localized: "course_evaluation_fill_rest_yourself"))
            }
            .sheet(item: Binding(get: { model.codeRequest.prompt }, set: { if $0 == nil { model.codeRequest.reply(nil) } })) { prompt in
                CourseEvaluationCaptchaSheet(
                    image: model.codeRequest.prompt?.image ?? prompt.image,
                    onNewImage: { await model.newPromptImage() },
                    onDone: { model.codeRequest.reply($0) }
                )
            }
    }

    /// A pull to refresh during a read waits for it instead of reading the school again. The read is
    /// not this view's task, so leaving the page does not cancel it into a failure.
    private func load() async {
        let signIn = signIn
        let auth = app.authService
        let running = read.value
        let mine = running ?? (UUID(), Task { [model] in
            await model.load(studentId: auth.storedStudentId, password: auth.storedPassword, signIn: signIn)
        })
        if running == nil {
            readFailed = false
            read.set(mine, for: signIn)
        }
        let succeeded = await mine.task.value
        guard read.value?.id == mine.id else { return }
        read.set(nil, for: signIn)
        readFailed = !succeeded
    }

    @ViewBuilder
    private var content: some View {
        if !app.authService.hasStoredCredentials {
            LoginRequiredView(
                layout: .page,
                title: String(localized: "common_not_signed_in"),
                message: String(localized: "common_sign_in_required_feature"),
                onPrimary: { app.router.presentNTUSTLogin() }
            )
            .centeredListRow()
        } else {
            switch model.phase {
            case .idle, .loading:
                EmptyView()
            case .closed:
                empty(String(localized: "course_evaluation_empty"))
            case .failed:
                empty(String(localized: "course_evaluation_load_failed"))
            case .open(let list):
                if list.courses.isEmpty {
                    empty(String(localized: "course_evaluation_empty"))
                }
                ForEach(CourseEvaluationSection.allCases) { section in
                    let courses = model.courses(in: section)
                    if !courses.isEmpty {
                        Section {
                            ForEach(courses) { row($0) }
                        } header: {
                            header(section)
                        }
                    }
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if app.authService.hasStoredCredentials {
            SyncStatusDotToolbarItem { statusDot }
        }
        if !signIn.isDemo {
            ToolbarItem(placement: .topBarTrailing) { CourseEvaluationBrowserMenu() }
        }
    }

    private var statusDot: some View {
        let status: ServerStatus = readFailed ? .failed : evaluationCheck == nil ? .unknown : .ok
        return SyncStatusDot(
            status: status,
            label: String(localized: "feature_course_evaluation"),
            icon: AppFeature.courseEvaluation.iconName,
            text: SyncStatusDot.statusText(status),
            isLoading: read.value != nil,
            lastSynced: evaluationCheck.map { .at($0.readStartedAt) } ?? .hidden
        )
    }

    private func empty(_ title: String) -> some View {
        EmptyStateView(icon: AppFeature.courseEvaluation.iconName, title: title)
            .padding(.vertical, TigerDuckTheme.Spacing.xxl)
            .centeredListRow()
    }

    private func header(_ section: CourseEvaluationSection) -> some View {
        HStack {
            Text(section.titleKey)
            Spacer()
            if !model.fillable(in: section).isEmpty {
                Button(String(localized: "course_evaluation_fill_all")) { confirming = section }
                    .font(.subheadline.weight(.semibold))
                    .textCase(nil)
                    .disabled(model.isBusy)
            }
        }
    }

    @ViewBuilder
    private func row(_ course: CourseEvaluationCourse) -> some View {
        let state = model.state(of: course)
        let label = CourseEvaluationRow(course: course, state: state)
        switch state {
        case .done, .sending:
            label
        case .withdrawn:
            label.disabled(true)
        case .pending, .needsHand:
            NavigationLink(value: course) { label }
                .disabled(model.isBusy)
        }
    }
}

private struct CourseEvaluationRow: View {
    let course: CourseEvaluationCourse
    let state: CourseEvaluations.RowState

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(course.name)
                    .font(TigerDuckTheme.Typography.body)
                    .foregroundStyle(state == .withdrawn ? Color.textSecondary.opacity(0.5) : Color.textPrimary)
                Text("\(course.courseNo)・\(course.teacher)")
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary.opacity(state == .withdrawn ? 0.5 : 1))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            mark
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(stateLabel))
    }

    @ViewBuilder
    private var mark: some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityHidden(true)
        case .sending:
            ProgressView()
        case .needsHand:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
        case .pending, .withdrawn:
            EmptyView()
        }
    }

    private var stateLabel: String {
        switch state {
        case .done: String(localized: "a11y_course_evaluation_done")
        case .withdrawn: ""
        case .pending: String(localized: "a11y_course_evaluation_pending")
        case .needsHand: String(localized: "a11y_course_evaluation_fill_yourself")
        case .sending: String(localized: "a11y_course_evaluation_sending")
        }
    }
}

extension CourseEvaluationSection {
    var titleKey: LocalizedStringResource {
        switch self {
        case .general: "course_evaluation_section_general"
        case .lecture: "course_evaluation_section_lecture"
        case .project: "course_evaluation_section_project"
        case .internship: "course_evaluation_section_internship"
        }
    }
}

/// Opens the school's own evaluation site in the TigerDuck browser, from the list and from a form.
struct CourseEvaluationBrowserMenu: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            Button {
                openURL(CourseEvaluations.entryURL)
            } label: {
                Label(String(localized: "action_open_in_browser"), systemImage: "safari")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }
}
