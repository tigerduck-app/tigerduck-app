#if os(iOS)
import UIKit

extension UIResponder {
    var nearestViewController: UIViewController? {
        sequence(first: self, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
    }
}
#endif
