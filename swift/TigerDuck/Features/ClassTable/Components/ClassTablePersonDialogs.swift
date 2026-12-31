import SwiftUI

struct ClassTablePersonDialogs: ViewModifier {
    @Bindable var people: ShownPersonModel

    func body(content: Content) -> some View {
        @Bindable var penPal = people.penPal
        content
            .alert(String(localized: "class_table_rename_title"), isPresented: $people.isRenamingPerson) {
                TextField(
                    people.nicknamePlaceholder.isEmpty ? String(localized: "class_table_nickname") : people.nicknamePlaceholder,
                    text: $people.nicknameDraft
                )
                Button(String(localized: "action_save")) {
                    people.saveNickname()
                }
                .disabled(!people.canSaveNickname)
                Button(String(localized: "action_cancel"), role: .cancel) {}
            }
            .alert(
                String(
                    format: String(localized: "class_table_remove_confirm"),
                    people.personInAlert?.nickname ?? ""
                ),
                isPresented: $people.isDeletingPerson
            ) {
                Button(String(localized: "action_remove"), role: .destructive) {
                    people.deletePersonInAlert()
                }
                Button(String(localized: "action_cancel"), role: .cancel) {}
            }
            .alert(
                String(format: String(localized: "pen_pal_end_confirm"), people.personInAlert?.nickname ?? ""),
                isPresented: $penPal.asksToEnd
            ) {
                Button(String(localized: "action_remove"), role: .destructive) {
                    people.endPenPalInAlert()
                }
                Button(String(localized: "pen_pal_end_and_block"), role: .destructive) {
                    people.endPenPalInAlert(blocking: true)
                }
                Button(String(localized: "action_cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "pen_pal_end_message"))
            }
            .alert(String(localized: penPal.failure.titleKey), isPresented: $penPal.showsFailed) {
                Button(String(localized: "action_got_it"), role: .cancel) {}
            }
            .alert(String(localized: "class_table_import_lookup_failed"), isPresented: $people.failures.showsLookupFailed) {
                Button(String(localized: "action_got_it"), role: .cancel) {}
            }
            .alert(String(localized: "bulletin_save_failed_title"), isPresented: $people.failures.showsSaveFailed) {
                Button(String(localized: "action_got_it"), role: .cancel) {}
            }
    }
}
