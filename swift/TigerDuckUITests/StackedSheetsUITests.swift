import XCTest

/// A flick on the two sheets of `UITestFixtureApp`. Only the system's own touches close the lower one
/// when a second dismissal is sent; the touches a unit test makes do not.
final class StackedSheetsUITests: XCTestCase {
    @MainActor
    func testAFlickClosesOnlyTheUpperSheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-stackedSheetsFixture"]
        app.launch()
        func at(_ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)) }

        let open = app.buttons["Open upper"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let upper = app.staticTexts["Upper"].firstMatch
        XCTAssertTrue(upper.waitForExistence(timeout: 10))
        at(0.7).press(forDuration: 0.05, thenDragTo: at(0.1), withVelocity: 900, thenHoldForDuration: 0.1)
        let isLarge = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in upper.frame.midY < app.frame.midY }, object: nil
        )
        XCTAssertEqual(XCTWaiter().wait(for: [isLarge], timeout: 5), .completed, "\(upper.frame)")

        at(0.2).press(forDuration: 0, thenDragTo: at(0.9), withVelocity: 4_000, thenHoldForDuration: 0)
        XCTAssertTrue(upper.waitForNonExistence(timeout: 5))
        XCTAssertFalse(open.waitForNonExistence(timeout: 3), "the lower sheet closed too")
        XCTAssertTrue(open.isHittable)
    }
}
