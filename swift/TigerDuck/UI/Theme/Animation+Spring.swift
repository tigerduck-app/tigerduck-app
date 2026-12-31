import SwiftUI

extension Animation {
    static let smoothSpring = Animation.spring(response: 0.35, dampingFraction: 0.8)
    static let quickSpring = Animation.spring(response: 0.25, dampingFraction: 0.7)
    static let pageTurn = Animation.smooth(duration: 0.4)
    static let listChange = Animation.snappy(duration: 0.28, extraBounce: 0)
}
