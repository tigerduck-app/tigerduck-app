import Defaults
import SwiftUI

struct SyncContentToggles: View {
    let question: SyncOffQuestion
    let signIn: SignIn
    var stopping: (SyncSwitch) -> [String] = { _ in [] }
    let set: (SyncSwitch, Bool) -> Void
    @Default(.syncCourses) private var courses
    @Default(.syncAssignments) private var assignments

    #if os(macOS)
    var body: some View {
        classTable
        if courses {
            toggle(.assignments, stored: $assignments)
                .padding(.leading, 16)
        }
    }
    #else
    var body: some View {
        Section {
            classTable
                .settingsItem(String(localized: SyncSwitch.courses.nameKey))
        }
        if courses {
            Section {
                toggle(.assignments, stored: $assignments)
                    .settingsItem(String(localized: SyncSwitch.assignments.nameKey))
            }
        }
    }
    #endif

    private var classTable: some View {
        toggle(.courses, stored: $courses)
            .disabled(question.isSending)
    }

    private func toggle(_ sync: SyncSwitch, stored: Binding<Bool>) -> some View {
        let choice = Binding(get: { stored.wrappedValue }, set: { set(sync, $0) })
        return Toggle(
            String(localized: sync.nameKey),
            isOn: question.binding(sync, choice, for: signIn, stopping: stopping(sync))
        )
    }
}
