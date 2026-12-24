import SwiftUI

/// A touch area of at least 44 points around a control that is drawn, and laid out, smaller.
struct TouchArea: Shape {
    var width: CGFloat = 44
    var height: CGFloat = 44

    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: min(0, (rect.width - width) / 2), dy: min(0, (rect.height - height) / 2)))
    }
}
