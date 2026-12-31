import UIKit

/// How a pen pal whose sharing is paused is marked in a list and above their class table.
enum PausedPenPalMark {
    static let symbol = "pause.circle"
    static var spoken: String { String(localized: "a11y_pen_pal_paused") }
}

extension ImportedPerson {
    func isPausedPenPal(ownSyncOff: Bool) -> Bool {
        penPal.map { $0.paused || ownSyncOff } ?? false
    }
}

extension ClassTableListRows.Row {
    func title(font: UIFont, traits: UITraitCollection) -> NSAttributedString {
        let title = NSMutableAttributedString(string: name, attributes: [.font: font])
        guard isPaused else { return title }
        let small = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        let image = UIImage(systemName: PausedPenPalMark.symbol, withConfiguration: UIImage.SymbolConfiguration(font: small))
        let trailing = NSMutableAttributedString(string: " ")
        if let image { trailing.append(NSAttributedString(attachment: NSTextAttachment(image: image))) }
        trailing.addAttributes([.font: small, .foregroundColor: UIColor.secondaryLabel], range: NSRange(location: 0, length: trailing.length))
        title.append(trailing)
        return title
    }
}
