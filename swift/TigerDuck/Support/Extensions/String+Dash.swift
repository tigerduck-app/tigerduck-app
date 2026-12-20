import Foundation

nonisolated extension String {
    var orDash: String {
        let shown = trimmingCharacters(in: .whitespacesAndNewlines)
        return shown.isEmpty ? "—" : shown
    }
}
