import SwiftUI

/// A student is asked before a sync switch goes off when something they use stops with it. Turning
/// TigerSync or the class table off on the last device that has both on also pauses every pen pal,
/// and there the switch goes off only once the backend took the change.
@MainActor
@Observable
final class SyncOffQuestion {
    struct Asked {
        let nameKey: LocalizedStringResource
        let stops: [String]
        var pausing: PenPalPausingSwitch?
        let signIn: SignIn
        let turnOff: () -> Void

        var message: String {
            [
                String.naming(stops, oneKey: "sync_off_stops_one", twoKey: "sync_off_stops_two"),
                pausing == nil ? nil : String(localized: "sync_off_pen_pals_message"),
            ].compactMap(\.self).joined(separator: "\n")
        }
    }

    var asked: Asked?
    var showsFailed = false
    private(set) var isSending = false
    private var shownOffWhileReading: ReadFor?

    private struct ReadFor: Equatable {
        let sync: SyncSwitch
        let signIn: SignIn
    }
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    @ObservationIgnored private var reads = 0
    @ObservationIgnored private let hasPenPals: () -> Bool
    @ObservationIgnored private let isLastSharingDevice: (SignIn) async -> Bool?

    /// `isLastSharingDevice` is nil when the backend did not say, and the student is asked then.
    init(hasPenPals: (() -> Bool)? = nil, isLastSharingDevice: ((SignIn) async -> Bool?)? = nil) {
        self.hasPenPals = hasPenPals ?? { ImportedClassTableStore.shared.hasPenPals }
        self.isLastSharingDevice = isLastSharingDevice ?? { await PenPalChanges().isLastSharingDevice(for: $0) }
    }

    /// `stopping` names what stops with the switch. `plain` is written only once it goes off, which
    /// can be after the screen with the switch has gone.
    func binding(
        _ sync: SyncSwitch, _ plain: Binding<Bool>, for signIn: SignIn, stopping: @autoclosure @escaping () -> [String] = []
    ) -> Binding<Bool> {
        let read = ReadFor(sync: sync, signIn: signIn)
        return Binding(
            get: { [self] in plain.wrappedValue && shownOffWhileReading != read },
            set: { [self] on in
                if on, shownOffWhileReading == read { return endRead() }
                guard !on, plain.wrappedValue else {
                    plain.wrappedValue = on
                    return
                }
                var question = Asked(nameKey: sync.nameKey, stops: stopping(), signIn: signIn) { plain.wrappedValue = false }
                guard let pausing = sync.pausesPenPals, hasPenPals() else { return askIfNeeded(question) }
                guard !isSending, shownOffWhileReading == nil else { return }
                shownOffWhileReading = read
                reads += 1
                let started = reads
                reading = Task {
                    let isLast = await isLastSharingDevice(signIn)
                    guard started == reads else { return }
                    endRead()
                    guard signIn.isCurrent, plain.wrappedValue else { return }
                    if isLast != false { question.pausing = pausing }
                    askIfNeeded(question)
                }
            }
        )
    }

    private func askIfNeeded(_ question: Asked) {
        if question.message.isEmpty { question.turnOff() } else { asked = question }
    }

    private func endRead() {
        reads += 1
        shownOffWhileReading = nil
    }

    @discardableResult
    func turnOff(_ asked: Asked, send: @escaping (PenPalPausingSwitch, SignIn) async throws -> Void) -> Task<Void, Never>? {
        self.asked = nil
        let signIn = asked.signIn
        guard !isSending, signIn.isCurrent else { return nil }
        guard let pausing = asked.pausing else {
            asked.turnOff()
            return nil
        }
        isSending = true
        return Task {
            defer { isSending = false }
            do {
                try await send(pausing, signIn)
                guard signIn.isCurrent else { return }
                asked.turnOff()
            } catch {
                showsFailed = signIn.isCurrent
            }
        }
    }
}

extension String {
    /// The sentence for one name or for two, nil for none.
    static func naming(_ names: [String], oneKey: LocalizedStringResource, twoKey: LocalizedStringResource) -> String? {
        switch names.count {
        case 0: nil
        case 1: String(format: String(localized: oneKey), names[0])
        default: String(format: String(localized: twoKey), names[0], names[1])
        }
    }
}

extension View {
    func syncOffQuestion(_ question: SyncOffQuestion, turnOff: @escaping (SyncOffQuestion.Asked) -> Void) -> some View {
        @Bindable var question = question
        let name = question.asked.map { String(localized: $0.nameKey) } ?? ""
        return alert(
            String(format: String(localized: "sync_off_title"), name),
            isPresented: Binding(get: { question.asked != nil }, set: { if !$0 { question.asked = nil } }),
            presenting: question.asked
        ) { asked in
            Button(String(localized: "action_turn_off"), role: .destructive) { turnOff(asked) }
            Button(String(localized: "action_cancel"), role: .cancel) {}
        } message: { asked in
            Text(asked.message)
        }
        .alert(String(localized: "error_network_unavailable"), isPresented: $question.showsFailed) {
            Button(String(localized: "action_confirm")) {}
        }
    }
}
