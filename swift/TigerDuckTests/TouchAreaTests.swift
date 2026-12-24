import SwiftUI
import Testing
@testable import TigerDuck

struct TouchAreaTests {
    @Test("a small control is touched 44 points wide and tall around its middle, a larger one over all of it", arguments: [
        (TouchArea(), CGRect(x: 0, y: 0, width: 14, height: 14), CGRect(x: -15, y: -15, width: 44, height: 44)),
        (TouchArea(), CGRect(x: 10, y: 0, width: 60, height: 18), CGRect(x: 10, y: -13, width: 60, height: 44)),
        (TouchArea(width: 30, height: 30), CGRect(x: 0, y: 0, width: 20, height: 24), CGRect(x: -5, y: -3, width: 30, height: 30)),
        (TouchArea(), CGRect(x: 0, y: 0, width: 80, height: 50), CGRect(x: 0, y: 0, width: 80, height: 50)),
    ])
    func area(shape: TouchArea, control: CGRect, touched: CGRect) {
        #expect(shape.path(in: control).boundingRect == touched)
    }
}
