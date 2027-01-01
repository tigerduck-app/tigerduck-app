#if DEBUG
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class DebugSettingsViewModel {
    var enabled: Bool
    var draftInstant: Date
    var frozen: Bool
    private(set) var effectiveNow: Date

    init() {
        let current = DebugClockController.shared.currentOverride()
        self.enabled = current != nil
        self.draftInstant = current?.instant ?? Date()
        self.frozen = current?.frozen ?? true
        self.effectiveNow = AppClock.now()
    }

    func observeEffectiveNow() async {
        effectiveNow = AppClock.now()
        while !Task.isCancelled {
            try? await AppClock.sleep(until: ContinuousClock.now + .seconds(1))
            effectiveNow = AppClock.now()
        }
    }

    func setEnabled(_ newValue: Bool) {
        enabled = newValue
        if newValue {
            pushOverride()
        } else {
            DebugClockController.shared.setOverride(nil)
        }
    }

    func setDraftInstant(_ newValue: Date) {
        draftInstant = newValue
        if enabled { pushOverride() }
    }

    func setFrozen(_ newValue: Bool) {
        frozen = newValue
        if enabled { pushOverride() }
    }

    private func pushOverride() {
        let override = ClockOverride(
            instant: draftInstant,
            frozen: frozen,
            savedAtReal: Date()
        )
        DebugClockController.shared.setOverride(override)
    }
}

struct DebugClockSections: View {
    let viewModel: DebugSettingsViewModel

    var body: some View {
        Section("Time override") {
            Toggle("Use fake time", isOn: Binding(
                get: { viewModel.enabled },
                set: { viewModel.setEnabled($0) }
            ))

            DatePicker(
                "Date & time",
                selection: Binding(
                    get: { viewModel.draftInstant },
                    set: { viewModel.setDraftInstant($0) }
                ),
                displayedComponents: [.date, .hourAndMinute]
            )
            .disabled(!viewModel.enabled)

            Picker("Mode", selection: Binding(
                get: { viewModel.frozen },
                set: { viewModel.setFrozen($0) }
            )) {
                Text("Frozen").tag(true)
                Text("Ticking").tag(false)
            }
            .pickerStyle(.segmented)
            .disabled(!viewModel.enabled)
        }

        Section("Effective now") {
            Text(viewModel.effectiveNow.formatted(date: .complete, time: .standard))
                .font(.system(.body, design: .monospaced))
        }
    }
}
#endif
