import XCTest

/// Walks the app with the demo account, for the tests that take screenshots of it.
@MainActor
final class AppDriver {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Launches the app, signed in with the demo account. `clock` is `frozenClock(at:)`'s argument.
    /// `offline` also refuses every request and fixes the academic calendar and the push device id.
    func launch(clock: String?, offline: Bool = false) {
        // The debug build's switch: a UI test counts as capturing the screen, and the protected
        // password field then never takes keyboard focus.
        app.launchArguments += ["-debug.disableScreenCaptureProtection", "YES"]
        if offline {
            XCTAssertNotEqual(Self.calendar, "<>", "ScreenCheckCalendar.json is not in the test bundle")
            app.launchArguments += ["-debug.offline", "YES", "-debug.pushDeviceId", "00000000-0000-4000-8000-000000000001",
                                    "-academicCalendarCache", Self.calendar]
        }
        if let clock {
            app.launchArguments += ["-debug.clock.override", clock, "-debug.clock.shareWithExtensions", "YES"]
        }
        app.launchEnvironment["TZ"] = "Asia/Taipei"
        app.launch()
        signInIfNeeded()
    }

    /// The debug build's frozen clock, `ClockOverride` in swift/TigerDuck/Support/Clock/ClockOverride.swift,
    /// as a launch argument.
    static func frozenClock(at instant: Date) -> String {
        struct Override: Encodable {
            let instant: Date
            let frozen = true
            let savedAtReal: Date
        }
        return argument((try? JSONEncoder().encode(Override(instant: instant, savedAtReal: instant))) ?? Data())
    }

    private static let calendar = argument(
        Bundle(for: AppDriver.self).url(forResource: "ScreenCheckCalendar", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) } ?? Data()
    )

    /// Data in the old-style property list form a launch argument takes.
    private static func argument(_ data: Data) -> String {
        "<" + data.map { String(format: "%02x", $0) }.joined() + ">"
    }

    var failureDescription: String {
        [app.debugDescription, springboard.debugDescription].joined(separator: "\n\n")
    }

    // MARK: - Steps

    func signInIfNeeded() {
        let home = tabButton("feature_home_short")
        let next = app.buttons[text("action_next")].firstMatch
        XCTAssertTrue(wait(timeout: 30) { home.exists || next.exists }, "neither onboarding nor the tab bar")
        guard !home.exists else { return }
        tapButton("action_next")
        for key in ["onboarding_privacy_policy_label", "onboarding_privacy_delete_account_label"] {
            let toggle = app.switches[text(key)].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), key)
            toggle.tap()
        }
        tapButton("action_next")
        tapButton("action_next")
        if !UIDevice.isPad { tapButton("action_next") }
        let account = DemoFixture.shared
        let studentId = app.textFields[text("sign_in_student_id")].firstMatch
        XCTAssertTrue(studentId.waitForExistence(timeout: 10))
        studentId.tap()
        studentId.typeText(account.studentId)
        // The password field keeps its placeholder out of the accessibility tree; return signs in.
        let password = app.secureTextFields.firstMatch
        password.tap()
        password.typeText(account.password + "\n")
        tapButtonPastPasswordOffer("onboarding_skip_for_now")
        tapButtonPastPasswordOffer("onboarding_start_button")
        XCTAssertTrue(home.waitForExistence(timeout: 30))
        // An offer that has not come yet can come over Home; a new launch starts without it.
        app.terminate()
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 30))
    }

    /// The mail sign-in card comes filled in with the school account, which is also the demo mailbox's.
    func signInToMailIfNeeded() {
        openFeature("feature_school_mail")
        let signIn = app.buttons[text("action_sign_in")].firstMatch
        if signIn.waitForExistence(timeout: 5) {
            signIn.tap()
            let notificationPermission = springboard.alerts.firstMatch
            if notificationPermission.waitForExistence(timeout: 10) {
                notificationPermission.buttons.element(boundBy: 1).tap()
            }
        }
        XCTAssertTrue(signIn.waitForNonExistence(timeout: 30))
    }

    func openTab(_ key: String) {
        tap(tabButton(key))
    }

    func openFeature(_ key: String) {
        // Some features have no shorter name for their tab.
        let shortKey = hasText(key + "_short") ? key + "_short" : key
        if tabButton(shortKey).exists {
            openTab(shortKey)
        } else {
            openTab("feature_more_short")
            let row = app.buttons[text(key)].firstMatch
            // More makes its rows as they scroll into view, as on the iPhone Duo's cover screen.
            for _ in 0..<3 where !row.waitForExistence(timeout: 3) {
                app.swipeUp()
            }
            tap(row)
            XCTAssertTrue(row.waitForNonExistence(timeout: 15))
        }
    }

    /// An iPad's floating tab bar is not in `tabBars`.
    func tabButton(_ key: String) -> XCUIElement {
        let label = text(key)
        let phone = app.tabBars.buttons[label]
        return phone.exists ? phone : app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    func openMoodleCourseRow(_ key: String) {
        openTab("feature_class_table_short")
        tap(courseButton(DemoFixture.shared.moodleCourseName))
        let row = app.buttons.matching(labelStartingWith: text(key)).firstMatch
        tap(row)
        XCTAssertTrue(row.waitForNonExistence(timeout: 15))
    }

    func courseButton(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    // MARK: - Helpers

    /// The target's Generate Localizations phase gives this bundle the app's strings.
    func text(_ key: String) -> String {
        let value = Bundle(for: Self.self).localizedString(forKey: key, value: nil, table: nil)
        XCTAssertNotEqual(value, key, "no string for \(key)")
        return value
    }

    private func hasText(_ key: String) -> Bool {
        Bundle(for: Self.self).localizedString(forKey: key, value: nil, table: nil) != key
    }

    /// The onboarding pages keep their neighbors' buttons in the tree.
    func shownButton(_ key: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label == %@", text(key))).allElementsBoundByIndex
            .first { $0.isHittable && $0.isEnabled }
    }

    func tapButton(_ key: String, file: StaticString = #filePath, line: UInt = #line) {
        var shown: XCUIElement?
        let found = wait {
            shown = self.shownButton(key)
            return shown != nil
        }
        XCTAssertTrue(found, "no \(key) button on screen", file: file, line: line)
        shown?.tap()
    }

    /// After the sign-in, iOS offers to save the password in an alert, once, at a moment no element
    /// marks; Not Now is its first button.
    func tapButtonPastPasswordOffer(_ key: String, file: StaticString = #filePath, line: UInt = #line) {
        let offer = app.alerts.firstMatch
        var declined = false
        while true {
            var shown: XCUIElement?
            let found = wait {
                shown = self.shownButton(key)
                return shown != nil || (!declined && offer.exists)
            }
            XCTAssertTrue(found, "no \(key) button on screen", file: file, line: line)
            guard found, !declined, offer.exists else {
                shown?.tap()
                return
            }
            offer.buttons.firstMatch.tap()
            declined = true
        }
    }

    func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element)", file: file, line: line)
        element.tap()
    }

    func wait(timeout: TimeInterval = 15, until condition: @escaping () -> Bool) -> Bool {
        let met = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter().wait(for: [met], timeout: timeout) == .completed
    }
}

extension XCUIElementQuery {
    func matching(labelStartingWith prefix: String) -> XCUIElementQuery {
        matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
    }
}

extension UIDevice {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}
