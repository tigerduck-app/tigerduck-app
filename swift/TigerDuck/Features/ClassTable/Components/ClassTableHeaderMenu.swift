import SwiftUI

struct ClassTableHeaderMenu: View {
    let viewModel: ClassTableViewModel
    let canExportPicture: Bool
    @Binding var export: ClassTableExportState
    @Binding var codeModel: PenPalCodeModel?
    var schoolTerm: @MainActor (_ code: String, _ ownTable: Bool) -> SchoolCalendar.Term? = {
        SchoolCalendar.term($0, ownTable: $1)
    }

    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @Environment(\.requestClassTableImport) private var requestImport
    // Read here and passed on to the export, whose renderer does not inherit
    // this view's environment.
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        HeaderMenuButton(accessibilityLabel: String(localized: "class_table_more_actions")) {
            if viewModel.shownPerson != nil {
                otherPersonActions
            } else {
                ownActions
            }
        }
    }

    @ViewBuilder
    private var ownActions: some View {
        Section {
            Button {
                viewModel.editor.dialogs.showAddCourse = true
            } label: {
                Label(String(localized: "add_course_title"), systemImage: "plus")
            }
            Button {
                viewModel.editor.dialogs.showsClubSubscriptions = true
            } label: {
                Label(String(localized: "class_table_subscribe_clubs"), systemImage: "person.2")
            }
            .disabled(!viewModel.showsClubs)
        }
        Section {
            Button {
                guard let app, let studentId = app.authService.storedStudentId else { return }
                codeModel = PenPalCodeModel(signIn: app.authService.session.currentSignIn, studentId: studentId)
            } label: {
                Label(String(localized: "class_table_share"), systemImage: "qrcode")
            }
            .disabled(export.isExporting || app?.authService.storedStudentId == nil)
        }
        Section {
            exportButton
            calendarButton
        }
        ClassTableResetSection { viewModel.editor.dialogs.showResetConfirm = true }
    }

    private var otherPersonActions: some View {
        ForEach(ClassTableOtherPersonAction.sections(isPenPal: viewModel.shownPerson?.penPal != nil), id: \.self) { section in
            Section {
                ForEach(section, id: \.self) { action in
                    if action == .exportScreenshot {
                        exportButton
                    } else if action == .exportCalendar {
                        calendarButton
                    } else {
                        Button(role: action.role) {
                            perform(action)
                        } label: {
                            Label(action.title, systemImage: action.systemImage)
                        }
                        .destructiveTint(action.role == .destructive)
                        .disabled(action == .endPenPal && viewModel.people.penPal.isBusy)
                        if action == .rename { PageSettingsButton() }
                    }
                }
            }
        }
    }

    private func perform(_ action: ClassTableOtherPersonAction) {
        switch action {
        case .exportScreenshot: exportScreenshot()
        case .exportCalendar: exportCalendar()
        case .importClassTable: requestImport()
        case .rename: viewModel.people.startRenamingPerson()
        case .remove: viewModel.people.startDeletingPerson()
        case .endPenPal: viewModel.people.startEndingPenPal()
        }
    }

    private var exportButton: some View {
        Button {
            exportScreenshot()
        } label: {
            Label(String(localized: "class_table_export_screenshot"), systemImage: "square.and.arrow.up")
        }
        .disabled(!canExportPicture || export.isExporting)
    }

    private func exportScreenshot() {
        guard let app else { return }
        shareFile {
            await ClassTableExporter.render(
                viewModel: viewModel,
                app: app,
                colorScheme: colorScheme,
                dynamicTypeSize: dynamicTypeSize,
                legibilityWeight: legibilityWeight,
                differentiateWithoutColor: differentiateWithoutColor
            )
        }
    }

    private var calendarButton: some View {
        Button {
            exportCalendar()
        } label: {
            Label(String(localized: "class_table_export_ics"), systemImage: "calendar")
        }
        .disabled(
            export.isExporting || calendarTerm == nil || !ClassTableCalendarFile.hasTimedMeeting(in: viewModel.courses)
        )
    }

    private var calendarTerm: SchoolCalendar.Term? {
        schoolTerm(viewModel.currentSemester, viewModel.shownPerson == nil)
    }

    private func exportCalendar() {
        guard let term = calendarTerm else { return }
        let events = ClassTableCalendarFile.events(of: viewModel, in: term)
        guard !events.isEmpty else {
            export.showsFailed = true
            return
        }
        let text = ClassTableCalendarFile.text(of: events, in: term, now: Date())
        let name = ClassTableExporter.fileName(
            title: String(localized: "feature_class_table"),
            semesterLabel: viewModel.displayLabel(for: viewModel.currentSemester),
            studentId: viewModel.shownPerson?.nickname,
            pathExtension: "ics"
        )
        shareFile { await ClassTableExporter.save(named: name) { Data(text.utf8) } }
    }

    private func shareFile(_ file: @escaping @MainActor () async -> URL?) {
        export.isExporting = true
        Task {
            let url = await file()
            export.isExporting = false
            if let url {
                export.file = ClassTableExportState.File(url: url)
            } else {
                export.showsFailed = true
            }
        }
    }
}

struct ClassTableResetSection: View {
    let reset: () -> Void

    var body: some View {
        Section {
            PageSettingsButton()
            Button(role: .destructive, action: reset) {
                Label(String(localized: "class_table_reset_title"), systemImage: "arrow.triangle.2.circlepath")
            }
            .destructiveTint()
        }
    }
}

struct ClassTableExportState {
    struct File: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var isExporting = false
    var file: File?
    var showsFailed = false
}

extension View {
    func classTableExportSheets(_ export: Binding<ClassTableExportState>) -> some View {
        sheet(item: export.file) { file in
            ShareSheet(url: file.url)
                .onDisappear { ClassTableExporter.discard(file.url) }
                // The heights UIKit gives the share sheet when it
                // presents one itself.
                .presentationDetents([.medium, .large])
        }
        .alert(String(localized: "class_table_export_failed"), isPresented: export.showsFailed) {
            Button(String(localized: "action_got_it"), role: .cancel) {}
        }
    }
}
