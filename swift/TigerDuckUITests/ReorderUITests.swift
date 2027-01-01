import XCTest

final class ReorderUITests: XCTestCase {
    @MainActor private var app: XCUIApplication { XCUIApplication() }

    @MainActor override func setUp() async throws {
        continueAfterFailure = false
        let app = app
        app.launchArguments = ["-reorderFixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["order"].waitForExistence(timeout: 30))
    }

    @MainActor private func expect(_ order: String, line: UInt = #line) {
        let text = app.staticTexts["order"]
        let isShown = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in text.label == order }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [isShown], timeout: 5), .completed, text.label, line: line)
    }

    @MainActor private func drag(_ element: XCUIElement, by distance: CGVector, hold: TimeInterval = 0.2) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.7, thenDragTo: start.withOffset(distance), withVelocity: 250, thenHoldForDuration: hold
        )
    }

    @MainActor func testAButtonInAStripIsDraggedFarBelowItWithoutBeingPressed() {
        drag(app.buttons["A"], by: CGVector(dx: 160, dy: 150))
        expect("BCADEFGH UpperLower 1234 0")
        app.buttons["B"].tap()
        expect("BCADEFGH UpperLower 1234 1")
        app.buttons["D"].swipeLeft()
        expect("BCADEFGH UpperLower 1234 1")
        XCTAssertTrue(app.buttons["H"].isHittable)
    }

    @MainActor func testAStripScrollsUnderAnItemHeldAtItsEdge() {
        let width = app.frame.width
        drag(app.buttons["A"], by: CGVector(dx: width - app.buttons["A"].frame.midX - 12, dy: 0), hold: 3)
        expect("BCDEFGHA UpperLower 1234 0")
    }

    @MainActor func testAStripStaysUnderAnItemHeldStillAtItsEdge() {
        app.buttons["E"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 2.5)
        expect("ABCDEFGH UpperLower 1234 0")
        XCTAssertTrue(app.buttons["A"].isHittable)
    }

    @MainActor func testAGridInsideAColumnKeepsItsOwnDrag() {
        drag(app.staticTexts["1"], by: CGVector(dx: 180, dy: 90))
        expect("ABCDEFGH UpperLower 2341 0")
        drag(app.staticTexts["Upper"], by: CGVector(dx: 60, dy: 200))
        expect("ABCDEFGH LowerUpper 2341 0")
    }
}
