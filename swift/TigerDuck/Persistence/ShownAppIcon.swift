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

    func write(_ icon: UIImage) {
        let bounds = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        defaults?.set(UIGraphicsImageRenderer(bounds: bounds, format: format).pngData { _ in icon.draw(in: bounds) }, forKey: Self.key)
    }
}
