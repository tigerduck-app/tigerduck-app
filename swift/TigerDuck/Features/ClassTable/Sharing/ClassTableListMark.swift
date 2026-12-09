import UIKit

extension ImportedPerson {
    /// A frozen class table carries the day it was last read, as the backend serves none since.
    /// One never read has nothing to be out of date.
    func listMark(ownSyncOff: Bool) -> ClassTableListRows.Row.Mark? {
        guard let penPal else { return .imported }
        if penPal.paused || ownSyncOff { return .paused }
        return penPal.allowsMe.liveClassTable || terms.isEmpty ? nil : .frozen(importedAt)
    }
}

extension ClassTableListRows.Row.Mark {
    var symbol: String {
        switch self {
        case .imported: "square.and.arrow.down"
        case .paused: "pause.circle"
        case .frozen: "snowflake"
        }
    }

    var day: String? {
        guard case .frozen(let date) = self else { return nil }
        return date.shortDateString
    }

    var spoken: String {
        switch self {
        case .imported: String(localized: "a11y_class_table_imported")
        case .paused: String(localized: "a11y_pen_pal_paused")
        case .frozen: String(format: String(localized: "a11y_pen_pal_frozen"), day ?? "")
        }
    }
}

extension ClassTableListRows.Row {
    func title(font: UIFont, traits: UITraitCollection) -> NSAttributedString {
        let title = NSMutableAttributedString(string: name, attributes: [.font: font])
        guard let mark else { return title }
        let small = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        let image = UIImage(systemName: mark.symbol, withConfiguration: UIImage.SymbolConfiguration(font: small))
        let trailing = NSMutableAttributedString(string: " ")
        if let image { trailing.append(NSAttributedString(attachment: NSTextAttachment(image: image))) }
        if let day = mark.day { trailing.append(NSAttributedString(string: " " + day)) }
        trailing.addAttributes([.font: small, .foregroundColor: UIColor.secondaryLabel], range: NSRange(location: 0, length: trailing.length))
        title.append(trailing)
        return title
    }
}
