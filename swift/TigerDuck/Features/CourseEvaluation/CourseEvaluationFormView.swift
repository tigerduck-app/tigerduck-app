import SwiftUI
import UIKit

struct CourseEvaluationFormView: View {
    @State private var model: CourseEvaluationDraft
    @State private var confirming = false
    @State private var confirmingFill = false
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    private let isDemo: Bool

    init(course: CourseEvaluationCourse, list: CourseEvaluations) {
        _model = State(initialValue: CourseEvaluationDraft(course: course, in: list))
        isDemo = list.isDemo
    }

    var body: some View {
        content
            .loadingReveal()
            .navigationTitle(model.course.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isDemo {
                    HeaderToolbarItem { OpenInBrowserMenu(url: CourseEvaluations.entryURL) }
                }
            }
            .task { await model.load() }
            .onAppear { CourseEvaluationReminder.screenAppeared() }
            .onDisappear { CourseEvaluationReminder.screenDisappeared() }
            .onChange(of: app.authService.session.currentSignIn) { dismiss() }
            .alert(String(localized: "action_send"), isPresented: $confirming) {
                Button(String(localized: "action_cancel"), role: .cancel) {}
                Button(String(localized: "action_send")) {
                    Task { if await model.send() { dismiss() } }
                }
            } message: {
                Text(String(localized: "course_evaluation_send_message"))
            }
            .alert(
                model.sendFailure.map { String(localized: $0) } ?? "",
                isPresented: Binding(get: { model.sendFailure != nil }, set: { if !$0 { model.sendFailure = nil } })
            ) {
                Button(String(localized: "action_got_it")) {}
            }
            .alert(String(localized: "course_evaluation_replace_answers_title"), isPresented: $confirmingFill) {
                Button(String(localized: "action_cancel"), role: .cancel) {}
                Button(String(localized: "action_replace"), role: .destructive) { model.fillBest() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ScrollView { LoadingSkeleton(layout: .rows(count: 6), policy: app.preferences.visualStylePolicy) }
        case .failed:
            LoadFailureView(title: String(localized: "course_evaluation_load_failed")) { Task { await model.load() } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toastHost()
        case .ready(let form):
            Form {
                ForEach(groups(of: form), id: \.offset) { group in
                    Section {
                        ForEach(group.element.questions) { question(question: $0) }
                    } header: {
                        if !group.element.title.isEmpty { Text(group.element.title) }
                    }
                }
                if let image = model.captchaImage {
                    Section(String(localized: "course_evaluation_code")) {
                        CourseEvaluationCaptchaRow(image: image, code: $model.captchaCode, isRenewing: model.isRenewingCaptcha) {
                            await model.newCaptchaImage()
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { actions }
            .disabled(model.isSending)
            .revealsAfterLoading()
        }
    }

    private var actions: some View {
        HStack(spacing: TigerDuckTheme.Spacing.sm) {
            Spacer()
            if model.canFillBest {
                Button {
                    if model.fillBestReplacesAnswers { confirmingFill = true } else { model.fillBest() }
                } label: {
                    Image(systemName: "wand.and.rays")
                }
                .glassButtonStyle()
                .buttonBorderShape(.circle)
                .accessibilityLabel(String(localized: "a11y_course_evaluation_fill_best"))
            }
            Button {
                confirming = true
            } label: {
                LoadingButtonLabel(isLoading: model.isSending) {
                    Text(String(localized: "action_send")).fontWeight(.semibold).lineLimit(1)
                }
            }
            .glassButtonStyle(prominent: true)
            .disabled(!model.canSend)
            .accessibilityLabel(
                model.isSending ? String(localized: "a11y_course_evaluation_sending") : String(localized: "action_send")
            )
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
    }

    @ViewBuilder
    private func question(question: CourseEvaluationForm.Question) -> some View {
        switch question.kind {
        case .single:
            Picker(selection: Binding(
                get: { model.answers.choices[question.index] },
                set: { model.answers.choices[question.index] = $0 }
            )) {
                Text(String(localized: "course_evaluation_not_selected")).tag(Int?.none)
                ForEach(Array(question.options.enumerated()), id: \.offset) { position, option in
                    Text(option.label).tag(Int?.some(position))
                }
            } label: {
                Text(question.title)
            }
            .pickerStyle(.menu)
        case .multiple:
            Text(question.title)
            ForEach(Array(question.options.enumerated()), id: \.offset) { position, option in
                let checked = model.answers.checked[question.index]?.contains(position) == true
                Button {
                    var set = model.answers.checked[question.index] ?? []
                    if checked { set.remove(position) } else { set.insert(position) }
                    model.answers.checked[question.index] = set
                } label: {
                    HStack {
                        Text(option.label).foregroundStyle(Color.textPrimary)
                        Spacer()
                        if checked { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                }
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
            if question.hasText { textBox(question) }
        case .text:
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
                Text(question.title)
                textBox(question)
            }
        }
    }

    private func textBox(_ question: CourseEvaluationForm.Question) -> some View {
        TextField(
            "",
            text: Binding(
                get: { model.answers.texts[question.index] ?? "" },
                set: { model.answers.texts[question.index] = $0 }
            ),
            axis: .vertical
        )
        .lineLimit(3...8)
        .accessibilityLabel(question.title)
    }

    private func groups(of form: CourseEvaluationForm) -> [(offset: Int, element: (title: String, questions: [CourseEvaluationForm.Question]))] {
        var groups: [(title: String, questions: [CourseEvaluationForm.Question])] = []
        for question in form.questions {
            if let last = groups.last, last.title == question.section {
                groups[groups.count - 1].questions.append(question)
            } else {
                groups.append((question.section, [question]))
            }
        }
        return Array(groups.enumerated()).map { (offset: $0.offset, element: $0.element) }
    }
}

struct CourseEvaluationCaptchaRow: View {
    let image: Data
    @Binding var code: String
    let isRenewing: Bool
    let onNewImage: () async -> Void

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            if let picture = UIImage(data: image) {
                Image(uiImage: picture)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 44)
                    .accessibilityLabel(String(localized: "a11y_course_evaluation_code_image"))
            }
            Button {
                Task { await onNewImage() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(isRenewing)
            .accessibilityLabel(String(localized: "a11y_course_evaluation_new_code"))
            CaptchaDigitsField(text: $code)
                .accessibilityLabel(String(localized: "course_evaluation_code"))
        }
    }
}

struct CourseEvaluationCaptchaSheet: View {
    let image: Data
    let isRenewing: Bool
    let onNewImage: () async -> Void
    let onDone: (String?) -> Void
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Form {
                CourseEvaluationCaptchaRow(image: image, code: $code, isRenewing: isRenewing, onNewImage: onNewImage)
            }
            .onChange(of: isRenewing) { code = "" }
            .navigationTitle(String(localized: "course_evaluation_enter_code"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "action_cancel")) { onDone(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "action_send")) { onDone(code) }
                        .disabled(isRenewing || code.count != 4)
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
    }
}

/// The number pad alone still takes pasted and dictated text.
struct CaptchaDigitsField: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .numberPad
        field.textContentType = .oneTimeCode
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .title3).pointSize, weight: .semibold)
        field.adjustsFontForContentSizeCategory = true
        field.textAlignment = .center
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        field.isEnabled = context.environment.isEnabled
        if field.text != text { field.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        let height = max(uiView.intrinsicContentSize.height, 30)
        return CGSize(width: proposal.width ?? 90, height: height)
    }

    static func accepts(_ current: String, replacing ranges: [NSRange], with string: String) -> Bool {
        let removed = ranges.reduce(0) { $0 + $1.length }
        return string.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
            && (current as NSString).length - removed + (string as NSString).length <= 4
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        @objc func editingChanged(_ sender: UITextField) {
            text.wrappedValue = sender.text ?? ""
        }

        @available(iOS 26.0, *)
        func textField(
            _ textField: UITextField, shouldChangeCharactersInRanges ranges: [NSValue], replacementString string: String
        ) -> Bool {
            CaptchaDigitsField.accepts(textField.text ?? "", replacing: ranges.map(\.rangeValue), with: string)
        }

        func textField(
            _ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String
        ) -> Bool {
            CaptchaDigitsField.accepts(textField.text ?? "", replacing: [range], with: string)
        }
    }
}
