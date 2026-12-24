#if canImport(UIKit)
import UIKit

extension UIView {
    func enclosing<Ancestor: UIView>(_: Ancestor.Type) -> Ancestor? {
        sequence(first: self, next: \.superview).dropFirst().lazy.compactMap { $0 as? Ancestor }.first
    }
}
#endif
