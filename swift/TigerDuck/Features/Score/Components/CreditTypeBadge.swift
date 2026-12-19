import SwiftUI

struct CreditTypeBadge: View {
    static let purple = Color.adaptive(light: Color(hex: 0x824B99), dark: Color(hex: 0xBB8FCE))
    static let red = Color.adaptive(light: Color(hex: 0xAF3427), dark: Color(hex: 0xFF7A72))

    let creditType: CreditType

    var body: some View {
        if let payload = descriptor {
            TintBadge(text: payload.label, tint: payload.color, font: .caption2.weight(.semibold))
        }
    }

    private var descriptor: (label: String, color: Color)? {
        switch creditType {
        case .normal, .unknown:
            return nil
        case .educationProgram:
            return (String(localized: "score_credit_type_education_program_short"), Self.purple)
        case .notCounted:
            return (String(localized: "score_credit_type_not_counted_short"), TigerDuckTheme.Tint.grey)
        case .notRequired:
            return (String(localized: "score_credit_type_not_required_short"), TigerDuckTheme.Tint.orange)
        case .notEarned:
            return (String(localized: "score_credit_type_not_earned_short"), Self.red)
        }
    }
}
