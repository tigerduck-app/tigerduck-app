import SwiftUI
import UIKit

/// The icon on the Home Screen, kept in the App Group for the Live Activity extension: iOS tells
/// only the app which alternate icon it shows.
nonisolated struct ShownAppIcon {
    static let key = "shownAppIcon"
    static let side: CGFloat = 24

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = AppUserDefaults.suite(AppUserDefaults.appGroupIdentifier)) {
        self.defaults = defaults
    }

    func read() -> Image? {
        defaults?.data(forKey: Self.key).flatMap { UIImage(data: $0) }.map { Image(uiImage: $0) }
    }

    /// Whether the icon differs from the one kept before.
    func write(_ icon: UIImage) -> Bool {
        let bounds = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let png = UIGraphicsImageRenderer(bounds: bounds, format: format).pngData { _ in icon.draw(in: bounds) }
        guard let defaults, defaults.data(forKey: Self.key) != png else { return false }
        defaults.set(png, forKey: Self.key)
        return true
    }
}
