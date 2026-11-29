#if os(iOS)
import Defaults
import PhotosUI
import SwiftUI

struct ClassTableImportScannerView: View {
    @Bindable var model: ClassTableImportModel
    /// Takes the user's share sheet, for the presenter to show once this screen has closed.
    let onShare: (ClassTableShareModel) -> Void
    /// Takes a TigerDuck Web sign-in link, for the presenter to open once this screen has closed.
    let onWebLogin: (WebLoginLink) -> Void
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var isEnteringLink = false
    @State private var enteredLink = ""
    @State private var ownTerms: [ClassTableShareModel.Term] = []
    @State private var torch = ScannerTorch()

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                QRScannerCamera(onCode: scanned, torch: torch)
                if model.isUpdating {
                    ProgressView().controlSize(.large)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: TigerDuckTheme.Spacing.lg) {
                    ScannerTorchToggle(torch: torch)
                    otherSources.disabled(!model.isIdle)
                }
                .labelStyle(.iconOnly)
                .controlSize(.large)
                .modifier(ScannerGlassIconButtonModifier())
                // Past this size three circles outgrow a 375pt-wide phone.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.bottom, TigerDuckTheme.Spacing.lg)
            }
            .environment(\.colorScheme, .dark)
            .navigationTitle(String(localized: "class_table_import"))
            .navigationBarTitleDisplayMode(.inline)
            // The bar takes its dark scheme only over a background it shows.
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                if let studentId = app.authService.storedStudentId, !ownTerms.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            model.cancel()
                            onShare(ClassTableShareModel(
                                studentId: studentId, terms: ownTerms, semesterLabel: ClassTableImportSummary.semesterLabel
                            ))
                            dismiss()
                        } label: {
                            Label(String(localized: "class_table_share"), systemImage: "qrcode")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.cancel()
                        dismiss()
                    } label: {
                        Label(String(localized: "action_close"), systemImage: "xmark")
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
            .alert(String(localized: "class_table_import_enter_link"), isPresented: $isEnteringLink) {
                TextField(String(localized: "class_table_import_link_placeholder"), text: $enteredLink)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(String(localized: "action_cancel"), role: .cancel) {}
                Button(String(localized: "action_import")) { linkEntered() }
                    .disabled(enteredLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .classTableImportPrompts(model, onConfirmScreen: false)
            .sheet(item: Binding(get: { model.pending }, set: { if $0 == nil { model.cancel() } })) { pending in
                ClassTableImportConfirmView(model: model, code: pending.code)
            }
        }
        .onAppear { ownTerms = Self.ownTerms(studentId: app.authService.storedStudentId) }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            model.readImage(load: { await Self.data(of: item) })
        }
        .onChange(of: model.isFinished) { _, isFinished in
            if isFinished { dismiss() }
        }
    }

    @ViewBuilder
    private var otherSources: some View {
        PhotosPicker(selection: $photo, matching: .images) {
            ScannerIconLabel(title: String(localized: "class_table_import_choose_photo"), systemImage: "photo.on.rectangle")
        }
        Button {
            enteredLink = ""
            isEnteringLink = true
        } label: {
            ScannerIconLabel(title: String(localized: "class_table_import_enter_link"), systemImage: "keyboard")
        }
    }

    /// A code the camera finds while a link is typed would open its screen under the alert. A
    /// TigerDuck Web sign-in's code is no class table's: it goes to its own page.
    private func scanned(_ text: String) -> Bool {
        guard !isEnteringLink else { return false }
        if model.isIdle, let link = WebLoginLink(text) {
            handOver(link)
            return true
        }
        return model.scanned(text)
    }

    private func linkEntered() {
        if let link = WebLoginLink(enteredLink) {
            handOver(link)
        } else {
            model.linkOpened(enteredLink)
        }
    }

    private func handOver(_ link: WebLoginLink) {
        model.cancel()
        onWebLogin(link)
        dismiss()
    }

    /// The terms the class table's share sheet offers, from the cache; none when the user has
    /// nothing to share or a student ID no code can hold.
    private static func ownTerms(studentId: String?) -> [ClassTableShareModel.Term] {
        guard let studentId, ClassTableShareCode.isUpperAlphanumerics(studentId.uppercased()[...]) else { return [] }
        let semester = SchoolTerms.selected(storedPick: Defaults[.classTableSelectedSemester])
        return ClassTableShareModel.terms(in: ClassTableViewModel.semesterOptions(including: semester))
    }

    private static func data(of item: PhotosPickerItem) async -> Data? {
        do {
            return try await item.loadTransferable(type: Data.self)
        } catch {
            AppLogger.captureError(error, context: ["phase": "classTableImport.loadPhoto"])
            return nil
        }
    }
}
#endif
