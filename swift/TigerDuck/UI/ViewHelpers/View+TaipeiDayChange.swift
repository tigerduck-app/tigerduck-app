import SwiftUI
import TigerDuckCore

extension View {
    func onTaipeiDayChange(_ action: @escaping () -> Void) -> some View {
        background {
            TimelineView(.everyMinute) { _ in
                let _ = AppClockState.shared.version
                Color.clear.onChange(of: TaipeiTime.dayKey(for: AppClock.now())) { action() }
            }
        }
    }
}
