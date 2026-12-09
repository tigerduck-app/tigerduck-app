import SwiftUI

/// Turning TigerSync or course sync off pauses every pen pal, so a student who has one is asked
/// first, and the switch goes off only once the backend took the change.
@MainActor
@Observable
final class SyncOffQuestion {
    struct Asked {
        let which: PenPalPausingSwitch
        let nameKey: LocalizedStringResource
        let signIn: SignIn
        let turnOff: () -> Void
    }

    var asked: Asked?
    var showsFailed = false
    private(set) var isSending = false
    @ObservationIgnored private let hasPenPals: () -> Bool

    init(hasPenPals: (() -> Bool)? = nil) {
        self.hasPenPals = hasPenPals ?? { ImportedClassTableStore.shared.hasPenPals }
    }

    /// `confirmed` runs after a turn-off the backend took, which can be after the screen with
    /// the switch has gone and no longer follows the change.
    /// `named` is the title of a switch that turns `which` off along with others.
    func binding(
        _ which: PenPalPausingSwitch, _ plain: Binding<Bool>, named: LocalizedStringResource? = nil, for signIn: SignIn,
        confirmed: @escaping () -> Void = {}
    ) -> Binding<Bool> {
        Binding(
            get: { plain.wrappedValue },
            set: { [self] on in
                guard !on, plain.wrappedValue, hasPenPals() else {
                    plain.wrappedValue = on
                    return
                }
                asked = Asked(which: which, nameKey: named ?? which.nameKey, signIn: signIn) {
                    plain.wrappedValue = false
                    confirmed()
                }
            }
        )
    }

    @discardableResult
    func turnOff(_ asked: Asked, send: @escaping (PenPalPausingSwitch, SignIn) async throws -> Void) -> Task<Void, Never>? {
        self.asked = nil
        let signIn = asked.signIn
        guard !isSending, signIn.isCurrent else { return nil }
        isSending = true
        return Task {
            defer { isSending = false }
            do {
                try await send(asked.which, signIn)
                guard signIn.isCurrent else { return }
                asked.turnOff()
            } catch {
                showsFailed = signIn.isCurrent
            }
        }
    }
}

extension PenPalPausingSwitch {
    var nameKey: LocalizedStringResource {
        switch self {
        case .tigerSync: "sync_courses_toggle"
        case .courses: "sync_content_class_table_all"
        }
    }
}

extension SyncOffQuestion {
    /// The backend pauses and resumes pen pals by this device's course switch, once it holds it.
    static func readPenPals(after sent: Task<Void, Never>, for signIn: SignIn) {
        guard ImportedClassTableStore.shared.hasPenPals else { return }
        SchoolRefresh.penPals(for: signIn, after: sent)
    }
}

extension View {
    func syncOffQuestion(_ question: SyncOffQuestion, turnOff: @escaping (SyncOffQuestion.Asked) -> Void) -> some View {
        @Bindable var question = question
        let name = question.asked.map { String(localized: $0.nameKey) } ?? ""
        return alert(
            String(format: String(localized: "sync_off_pen_pals_title"), name),
            isPresented: Binding(get: { question.asked != nil }, set: { if !$0 { question.asked = nil } }),
            presenting: question.asked
        ) { asked in
            Button(String(localized: "action_turn_off"), role: .destructive) { turnOff(asked) }
            Button(String(localized: "action_cancel"), role: .cancel) {}
        } message: { _ in
            Text(String(localized: "sync_off_pen_pals_message"))
        }
        .alert(String(localized: "error_network_unavailable"), isPresented: $question.showsFailed) {
            Button(String(localized: "action_confirm")) {}
        }
    }
}
