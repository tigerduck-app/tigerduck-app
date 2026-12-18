import XCTest

/// `tools/app_store_screenshots.py` runs these with `SCREENSHOTS_DIR`; without it they skip.
final class AppStoreScreenshotTests: XCTestCase {
    private var driver: AppDriver!
    private var outputDirectory: URL!
    private var app: XCUIApplication { driver.app }
    private var springboard: XCUIApplication { driver.springboard }

    override func setUp() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["SCREENSHOTS_DIR"] else {
            throw XCTSkip("SCREENSHOTS_DIR is not set")
        }
        outputDirectory = URL(filePath: directory, directoryHint: .isDirectory)
        continueAfterFailure = false
        await MainActor.run {
            driver = AppDriver()
            driver.launch(clock: environment["SCREENSHOTS_CLOCK"])
        }
    }

    override func tearDown() async throws {
        guard let outputDirectory, (testRun?.totalFailureCount ?? 0) > 0 else { return }
        let name = name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.last ?? "test"
        let description = await MainActor.run { driver.failureDescription }
        try? description.write(to: outputDirectory.appending(path: "\(name)-failed.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    func test01Home() throws {
        let assignment = app.buttons.matching(labelStartingWith: DemoFixture.shared.moodleAssignmentTitle).firstMatch
        XCTAssertTrue(assignment.waitForExistence(timeout: 15))
        capture("01-home")
    }

    @MainActor
    func test02ClassTable() throws {
        driver.openTab("feature_class_table_short")
        XCTAssertTrue(driver.courseButton(DemoFixture.shared.moodleCourseName).waitForExistence(timeout: 15))
        capture("02-class-table")
    }

    @MainActor
    func test03CourseMembers() throws {
        driver.openMoodleCourseRow("course_detail_members_label")
        capture("03-course-members")
    }

    @MainActor
    func test04CourseAnnouncements() throws {
        driver.openMoodleCourseRow("feature_announcements")
        capture("04-course-announcements")
    }

    @MainActor
    func test05Assignment() throws {
        let row = app.buttons.matching(labelStartingWith: DemoFixture.shared.moodleAssignmentTitle).firstMatch
        driver.tap(row)
        XCTAssertTrue(row.waitForNonExistence(timeout: 15))
        capture("05-assignment")
    }

    @MainActor
    func test06Scores() throws {
        driver.openFeature("feature_score")
        capture("06-scores")
    }

    @MainActor
    func test07Mail() throws {
        driver.signInToMailIfNeeded()
        capture("07-mail")
    }

    @MainActor
    func test08Calendar() throws {
        driver.openFeature("feature_calendar")
        capture("08-calendar")
    }

    @MainActor
    func test09LibraryQR() throws {
        driver.openFeature("feature_library")
        capture("09-library-qr")
    }

    @MainActor
    func test10LiveActivityLockScreen() throws {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        XCTAssertTrue(driver.wait(timeout: 30) { self.liveActivity.exists }, "no Live Activity on the Lock Screen")
        // The first time, iOS asks under the activity whether to allow the app's Live Activities,
        // with Allow second.
        let answers = springboard.buttons.matching(identifier: "swipe-action-button-identifier")
        if answers.count == 2 {
            answers.element(boundBy: 1).tap()
            XCTAssertTrue(answers.firstMatch.waitForNonExistence(timeout: 10))
        }
        capture("10-live-activity-lock-screen")
        XCUIDevice.shared.press(.home)
    }

    @MainActor
    func test11LiveActivityDynamicIsland() throws {
        // Over the Home Screen the island would sit above the UI test runner's icon.
        XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        XCTAssertTrue(driver.wait(timeout: 30) { self.liveActivity.exists }, "no Live Activity in the Dynamic Island")
        liveActivity.press(forDuration: 1)
        capture("11-live-activity-dynamic-island")
        XCUIDevice.shared.press(.home)
    }

    @MainActor
    func test12EmptyClassrooms() throws {
        driver.openFeature("feature_empty_classroom")
        capture("12-empty-classrooms")
    }

    @MainActor
    func test13Clubs() throws {
        driver.openTab("feature_class_table_short")
        driver.tap(app.buttons[driver.text("class_table_more_actions")].firstMatch)
        driver.tapButton("class_table_subscribe_clubs")
        XCTAssertTrue(app.searchFields[driver.text("class_table_club_search_prompt")].waitForExistence(timeout: 15))
        capture("13-clubs")
    }

    // MARK: - Helpers

    /// The Lock Screen's activity names its course; the Dynamic Island's compact one, only the room.
    private var liveActivity: XCUIElement {
        let texts = DemoFixture.shared.courses.flatMap { [$0.name.shown, $0.classroom].compactMap(\.self) }
        let labels = texts.map { NSPredicate(format: "label CONTAINS %@", $0) }
        return springboard.descendants(matching: .any)
            .matching(NSCompoundPredicate(orPredicateWithSubpredicates: labels)).firstMatch
    }

    private func capture(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        XCTAssertNoThrow(try png.write(to: outputDirectory.appending(path: "\(name).png")))
    }
}
