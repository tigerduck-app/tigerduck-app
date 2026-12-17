import Defaults
import SwiftUI

struct ClassTableShareSheet: View {
    #if os(macOS)
    @Environment(\.dismiss) private var dismiss
    #endif
    @Bindable var model: ClassTableShareModel

    private static let codeSide: CGFloat = 260

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            Text(String(localized: "class_table_share"))
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 16)
            form
            Divider()
            HStack {
                Spacer()
                CopyLinkButton(link: model.link)
                Button(String(localized: "action_done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                // A sheet takes Escape only through a cancel button, and Done keeps Return.
                Button("") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 360, idealWidth: 420, minHeight: 520, idealHeight: 560)
        #else
        form
            .navigationTitle(String(localized: "class_table_export"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    CopyLinkButton(link: model.link)
                }
            }
        #endif
    }

    private var form: some View {
        Form {
            Section {
                VStack(spacing: TigerDuckTheme.Spacing.md) {
                    if let image = model.qrCode {
                        Image(image, scale: 1, label: Text(String(localized: "a11y_class_table_share_qr")))
                            .resizable()
                            .interpolation(.none)
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: Self.codeSide)
                            .clipShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm, style: .continuous))
                    } else {
                        Text(String(localized: "library_qr_generate_failed"))
                            .font(TigerDuckTheme.Typography.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(width: Self.codeSide, height: Self.codeSide)
                    }
                    Text(model.caption)
                        .font(TigerDuckTheme.Typography.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                Picker(String(localized: "class_table_semester_picker_label"), selection: $model.selection) {
                    ForEach(model.options, id: \.self) { option in
                        Text(model.label(for: option)).tag(option)
                    }
                }
                .pickerStyle(.menu)
                Toggle(String(localized: "class_table_share_tat_compatible"), isOn: $model.isTATCompatible)
                    .disabled(!model.offersTAT)
            }
        }
        .formStyle(.grouped)
    }
}

struct CopyLinkButton: View {
    let link: String?
    @State private var isCopied = false
    @State private var copies = 0

    var body: some View {
        Button {
            guard let link else { return }
            Pasteboard.copy(link)
            AccessibilityNotification.Announcement(String(localized: "class_table_share_link_copied")).post()
            isCopied = true
            copies += 1
        } label: {
            Label(String(localized: "class_table_share_copy_link"), systemImage: isCopied ? "checkmark" : "link")
        }
        .labelStyle(.iconOnly)
        .help(String(localized: "class_table_share_copy_link"))
        .disabled(link == nil)
        .onChange(of: link) { isCopied = false }
        .task(id: copies) {
            try? await AppClock.sleep(until: ContinuousClock.now + .seconds(1.5))
            if !Task.isCancelled { isCopied = false }
        }
    }
}

#if os(macOS)
extension View {
    func classTableShareSheet(model: Binding<ClassTableShareModel?>, signIn: SignIn) -> some View {
        sheet(item: model) { ClassTableShareSheet(model: $0) }
            .onChange(of: signIn) { model.wrappedValue = nil }
    }
}
#else
struct ClassTableExportPage: View {
    let studentId: String?
    @State private var model: ClassTableShareModel?

    var body: some View {
        Group {
            if let model {
                ClassTableShareSheet(model: model)
            } else {
                Color.backgroundPrimary
                    .navigationTitle(String(localized: "class_table_export"))
                    .inlineNavigationTitle()
            }
        }
        .onAppear { model = model ?? Self.model(studentId: studentId) }
    }

    static func terms() -> [ClassTableShareModel.Term] {
        let semester = SchoolTerms.selected(storedPick: Defaults[.classTableSelectedSemester])
        return ClassTableShareModel.terms(in: ClassTableViewModel.semesterOptions(including: semester))
    }

    static func model(studentId: String?) -> ClassTableShareModel? {
        guard let studentId, ClassTableShareCode.isUpperAlphanumerics(studentId.uppercased()[...]) else { return nil }
        let terms = terms()
        guard !terms.isEmpty else { return nil }
        return ClassTableShareModel(
            studentId: studentId, terms: terms,
            selecting: SchoolTerms.selected(storedPick: Defaults[.classTableSelectedSemester]),
            semesterLabel: ClassTableImportSummary.semesterLabel
        )
    }
}
#endif
