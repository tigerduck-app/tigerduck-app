import XCTest

/// The pages `tools/screen_check.py` compares between versions, each shot light and dark. They run
/// only when the checkout has `.out/screens`, which the script makes; CI's has none.
final class ScreenCheckTests: XCTestCase {
    private var driver: AppDriver!
    private var app: XCUIApplication { driver.app }

    /// Tuesday of the demo week, so every run shows the same dates.
    private static let instant = ISO8601DateFormatter().date(from: "2026-12-15T09:41:00+08:00") ?? .now
    private static let output = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: ".out/screens")

    override func setUp() async throws {
        guard FileManager.default.fileExists(atPath: Self.output.path(percentEncoded: false)) else {
            throw XCTSkip(".out/screens is missing")
        }
        continueAfterFailure = false
        await MainActor.run {
            XCUIDevice.shared.appearance = .light
            driver = AppDriver()
            driver.launch(clock: AppDriver.frozenClock(at: Self.instant), offline: true)
        }
    }

    override func tearDown() async throws {
        guard driver != nil else { return }
        let description = await MainActor.run {
            XCUIDevice.shared.appearance = .light
            return driver.failureDescription
        }
        guard (testRun?.totalFailureCount ?? 0) > 0 else { return }
        try? description.write(to: Self.output.appending(path: "\(method)-failed.txt"), atomically: true, encoding: .utf8)
    }

    /// The name `-only-testing` takes, such as `test302Mail`.
    private var method: String {
        name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.last ?? "test"
    }

    // MARK: - Home

    @MainActor
    func test101Home() {
        XCTAssertTrue(assignmentRow.waitForExistence(timeout: 15))
        shoot("home")
    }

    @MainActor
    func test102Assignment() {
        driver.tap(assignmentRow)
        XCTAssertTrue(assignmentRow.waitForNonExistence(timeout: 15))
        shoot("assignment")
    }

    @MainActor
    func test103AssignmentCourse() {
        driver.tap(assignmentRow)
        XCTAssertTrue(assignmentRow.waitForNonExistence(timeout: 15))
        driver.tap(app.buttons[DemoFixture.shared.moodleCourseName].firstMatch)
        XCTAssertTrue(app.buttons.matching(labelStartingWith: driver.text("course_detail_files_label")).firstMatch.waitForExistence(timeout: 15))
        shoot("assignment-course")
    }

    @MainActor
    func test104Inbox() {
        driver.tap(app.buttons[driver.text("inbox_title")].firstMatch)
        XCTAssertTrue(app.buttons[driver.text("inbox_show_unread_only_action")].firstMatch.waitForExistence(timeout: 15))
        shoot("inbox")
    }

    // MARK: - Pen pals

    @MainActor
    func test151PenPals() {
        driver.openFeature("feature_pen_pals")
        XCTAssertTrue(app.buttons[driver.text("pen_pal_requests_title")].firstMatch.waitForExistence(timeout: 15))
        shoot("pen-pals")
    }

    @MainActor
    func test152PenPalRequests() {
        driver.openFeature("feature_pen_pals")
        driver.tap(app.buttons[driver.text("pen_pal_requests_title")].firstMatch)
        XCTAssertTrue(app.buttons[driver.text("pen_pal_accept")].firstMatch.waitForExistence(timeout: 15))
        shoot("pen-pal-requests")
    }

    @MainActor
    func test153PenPalCode() {
        driver.openFeature("feature_pen_pals")
        driver.tap(app.buttons[driver.text("pen_pal_add_title")].firstMatch)
        driver.tapButton("pen_pal_my_code")
        XCTAssertTrue(app.images[driver.text("a11y_pen_pal_code_qr")].firstMatch.waitForExistence(timeout: 15))
        shoot("pen-pal-code")
    }

    @MainActor
    func test154PenPal() {
        driver.openFeature("feature_pen_pals")
        driver.tap(app.buttons.matching(labelStartingWith: DemoFixture.shared.penPals[0].shownName).firstMatch)
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 15))
        shoot("pen-pal")
    }

    // MARK: - Class table

    @MainActor
    func test201ClassTable() {
        openClassTable()
        shoot("class-table")
    }

    @MainActor
    func test202ClassTableMenu() {
        openClassTableMenu()
        shoot("class-table-menu")
    }

    @MainActor
    func test203Clubs() {
        openClassTableMenu()
        driver.tapButton("class_table_subscribe_clubs")
        XCTAssertTrue(app.searchFields[driver.text("action_search")].waitForExistence(timeout: 15))
        shoot("clubs")
    }

    @MainActor
    func test204ShareClassTable() {
        openClassTableMenu()
        driver.tapButton("class_table_share")
        shoot("class-table-share")
    }

    @MainActor
    func test205AddCourse() {
        openClassTableMenu()
        driver.tapButton("add_course_title")
        shoot("add-course")
    }

    @MainActor
    func test206ClassTableSwitcher() {
        openClassTable()
        driver.tabButton("feature_class_table_short").press(forDuration: 1)
        shoot("class-table-switcher")
    }

    @MainActor
    func test211Course() {
        openClassTable()
        driver.tap(driver.courseButton(DemoFixture.shared.moodleCourseName))
        XCTAssertTrue(app.buttons.matching(labelStartingWith: driver.text("course_detail_members_label")).firstMatch
            .waitForExistence(timeout: 15))
        shoot("course")
    }

    @MainActor
    func test212CourseMembers() {
        driver.openMoodleCourseRow("course_detail_members_label")
        shoot("course-members")
    }

    @MainActor
    func test213CourseAnnouncements() {
        driver.openMoodleCourseRow("feature_announcements")
        shoot("course-announcements")
    }

    @MainActor
    func test214CourseAssignments() {
        driver.openMoodleCourseRow("course_detail_assignments_label")
        shoot("course-assignments")
    }

    @MainActor
    func test215CourseGrades() {
        driver.openMoodleCourseRow("course_detail_moodle_grades_label")
        shoot("course-grades")
    }

    @MainActor
    func test216CourseFiles() {
        driver.openMoodleCourseRow("course_detail_files_label")
        shoot("course-files")
    }

    @MainActor
    func test217CourseForums() {
        driver.openMoodleCourseRow("course_detail_forums_label")
        shoot("course-forums")
    }

    @MainActor
    func test218CourseLabel() {
        driver.openMoodleCourseRow("course_detail_files_label")
        let label = NSPredicate(format: "label CONTAINS %@", DemoFixture.shared.moodleLabelText)
        driver.tap(app.buttons.matching(label).firstMatch)
        XCTAssertTrue(app.staticTexts.matching(label).firstMatch
            .waitForExistence(timeout: 15))
        shoot("course-label")
    }

    @MainActor
    func test219CourseImageLabel() {
        driver.openMoodleCourseRow("course_detail_files_label")
        let row = app.buttons[driver.text("moodle_materials_image_label")].firstMatch
        driver.tap(row)
        XCTAssertTrue(row.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.images[driver.text("moodle_materials_image_label")].firstMatch.waitForExistence(timeout: 15))
        shoot("course-image-label")
    }

    @MainActor
    func test220CourseCodeFile() {
        openCodeFile()
        shoot("course-code-file", followsAppearance: false)
    }

    @MainActor
    func test221CourseCodeFileMenu() {
        openCodeFile()
        driver.tap(app.buttons[driver.text("action_more_actions")].firstMatch)
        XCTAssertTrue(app.buttons[driver.text("file_viewer_wrap_lines")].firstMatch.waitForExistence(timeout: 5))
        shoot("course-code-file-menu")
    }

    @MainActor
    func test222CourseCodeFileLightTheme() {
        openCodeFile()
        driver.tap(app.buttons[driver.text("action_more_actions")].firstMatch)
        let darkTheme = app.buttons[driver.text("file_viewer_dark_theme")].firstMatch
        driver.tap(darkTheme)
        XCTAssertTrue(darkTheme.waitForNonExistence(timeout: 5))
        shoot("course-code-file-light-theme", followsAppearance: false)
        driver.tap(app.buttons[driver.text("action_more_actions")].firstMatch)
        driver.tap(darkTheme)
        XCTAssertTrue(darkTheme.waitForNonExistence(timeout: 5))
    }

    // MARK: - Mail

    @MainActor
    func test301MailSignIn() {
        driver.openFeature("feature_school_mail")
        XCTAssertTrue(app.buttons[driver.text("action_sign_in")].firstMatch.waitForExistence(timeout: 15))
        shoot("mail-sign-in")
    }

    @MainActor
    func test302Mail() {
        driver.signInToMailIfNeeded()
        shoot("mail")
    }

    @MainActor
    func test303MailSearch() {
        driver.signInToMailIfNeeded()
        revealSearch()
        shoot("mail-search")
    }

    @MainActor
    func test304MailCompose() {
        driver.signInToMailIfNeeded()
        driver.tap(app.buttons[driver.text("school_mail_compose")].firstMatch)
        shoot("mail-compose")
    }

    /// Last of the mail pages: opening a message marks it read.
    @MainActor
    func test309MailMessage() {
        driver.signInToMailIfNeeded()
        let message = app.collectionViews.firstMatch.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", DemoFixture.shared.newestInboxSubject)).firstMatch
        driver.tap(message)
        XCTAssertTrue(message.waitForNonExistence(timeout: 15))
        XCTAssertFalse(app.buttons[driver.text("school_mail_send")].exists, "opened the editor")
        shoot("mail-message")
    }

    // MARK: - Library and More

    @MainActor
    func test401Library() {
        driver.openFeature("feature_library")
        shoot("library")
    }

    @MainActor
    func test501More() {
        driver.openTab("feature_more_short")
        shoot("more")
    }

    @MainActor
    func test502Calendar() {
        driver.openFeature("feature_calendar")
        shoot("calendar")
    }

    @MainActor
    func test503Announcements() {
        driver.openFeature("feature_announcements")
        shoot("announcements")
    }

    @MainActor
    func test504AnnouncementsSearch() {
        driver.openFeature("feature_announcements")
        revealSearch()
        shoot("announcements-search")
    }

    @MainActor
    func test505Scores() {
        driver.openFeature("feature_score")
        shoot("scores")
    }

    @MainActor
    func test506CourseEvaluation() {
        driver.openFeature("feature_course_evaluation")
        shoot("course-evaluation")
    }

    @MainActor
    func test507InformationSystem() {
        driver.openFeature("feature_information_system")
        shoot("information-system")
    }

    @MainActor
    func test508EmptyClassrooms() {
        driver.openFeature("feature_empty_classroom")
        shoot("empty-classrooms")
    }

    // MARK: - Settings

    @MainActor
    func test601Settings() {
        openSettings()
        let notice = app.buttons[driver.text("settings_notifications_disabled_warning")]
        _ = notice.waitForExistence(timeout: 15)
        shoot("settings")
    }

    @MainActor func test612NotificationPermissions() {
        shootSettingsPage("notification_permission_settings_nav_title", as: "settings-notification-permissions")
    }
    @MainActor func test615BulletinNotifications() { shootSettingsPage("bulletin_notifications_title", as: "settings-bulletin-notifications") }
    @MainActor func test616MoodleNotifications() {
        shootSettingsPage("moodle_notification_settings_title", as: "settings-moodle-notifications")
    }
    @MainActor func test621HomePage() { shootSettingsPage("feature_home", as: "settings-home") }
    @MainActor func test622ClassTablePage() { shootSettingsPage("feature_class_table", as: "settings-class-table") }
    @MainActor func test623MailPage() { shootSettingsPage("feature_school_mail", as: "settings-mail") }
    @MainActor func test625BrowserPage() { shootSettingsPage("settings_page_browser", as: "settings-browser") }
    @MainActor func test626MoodlePage() { shootSettingsPage("settings_page_moodle", as: "settings-moodle") }
    @MainActor func test631CloudSync() { shootSettingsPage("cloud_sync_title", as: "settings-cloud-sync") }
    @MainActor func test632AppIcon() { shootSettingsPage("settings_app_icon", as: "settings-app-icon") }
    @MainActor func test633Storage() { shootSettingsPage("settings_storage_title", as: "settings-storage") }
    @MainActor func test634AboutOthers() { shootSettingsPage("settings_about_others", as: "settings-about-others") }
    @MainActor func test635TabEditor() { shootSettingsPage("tab_editor_title", as: "settings-tab-editor") }

    // MARK: - Steps

    @MainActor
    private var assignmentRow: XCUIElement {
        app.buttons.matching(labelStartingWith: DemoFixture.shared.moodleAssignmentTitle).firstMatch
    }

    @MainActor
    private func openClassTable() {
        driver.openTab("feature_class_table_short")
        XCTAssertTrue(driver.courseButton(DemoFixture.shared.moodleCourseName).waitForExistence(timeout: 15))
    }

    @MainActor
    private func openCodeFile() {
        driver.openMoodleCourseRow("course_detail_files_label")
        let name = DemoFixture.shared.moodleCodeFileName
        let row = app.buttons.matching(labelStartingWith: name).firstMatch
        let list = app.scrollViews.firstMatch
        for _ in 0..<10 where !(row.exists && row.isHittable) { list.swipeDown(velocity: .slow) }
        for _ in 0..<20 where !(row.exists && row.isHittable) { list.swipeUp(velocity: .slow) }
        driver.tap(row)
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 15))
    }

    @MainActor
    private func openClassTableMenu() {
        openClassTable()
        // A menu opened while the page still settles rests some pixels lower.
        sleep(1)
        driver.tap(app.buttons[driver.text("class_table_more_actions")].firstMatch)
        XCTAssertTrue(driver.wait { self.driver.shownButton("class_table_share") != nil })
    }

    @MainActor
    private func revealSearch() {
        app.collectionViews.firstMatch.swipeDown()
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", driver.text("action_search"))).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search field")
    }

    @MainActor
    private func openSettings() {
        driver.openTab("feature_more_short")
        driver.tap(app.buttons[driver.text("feature_settings")].firstMatch)
        XCTAssertTrue(app.buttons[driver.text("feature_settings")].firstMatch.waitForNonExistence(timeout: 15))
    }

    /// Settings rows share their names with tabs, so the row is looked up in the list. A row with a
    /// value reads as its name, a separator and the value.
    @MainActor
    private func shootSettingsPage(_ key: String, as name: String) {
        openSettings()
        let title = driver.text(key)
        let list = app.collectionViews.firstMatch
        let row = list.buttons.matching(NSPredicate(
            format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", title, title + "、", title + ", "
        )).firstMatch
        bring(row, clearOfTheBarsIn: list)
        // A tap while the page still slides in is lost.
        sleep(1)
        driver.tap(row)
        XCTAssertTrue(driver.wait { !row.isHittable })
        shoot(name)
    }

    /// The bars cover the highest and lowest rows: a tap there scrolls to the top or opens a tab.
    @MainActor
    private func bring(_ row: XCUIElement, clearOfTheBarsIn list: XCUIElement) {
        let height = app.frame.height
        let reachable = height * 0.2...height * 0.7
        for _ in 0..<12 where !(row.exists && row.isHittable && reachable.contains(row.frame.midY)) {
            guard row.exists, row.frame.midY < reachable.lowerBound else {
                list.swipeUp(velocity: .slow)
                continue
            }
            // One swipe moves the list further than the bars leave free, so it can pass the row by.
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            let distance = min(height * 0.45 - row.frame.midY, height * 0.45)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                        withVelocity: .default, thenHoldForDuration: 0.3)
        }
    }

    /// Light, then dark, once the page has settled. `<name>.test` names the test, so the script can
    /// shoot a page again. A page drawn in its own theme, such as the file viewer's, looks the same in both.
    @MainActor
    private func shoot(_ name: String, followsAppearance: Bool = true) {
        for (appearance, look) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            let before = !followsAppearance || XCUIDevice.shared.appearance == appearance
                ? nil : XCUIScreen.main.screenshot().pngRepresentation
            XCUIDevice.shared.appearance = appearance
            let png = settledScreen(unlike: before)
            XCTAssertNoThrow(try png.write(to: Self.output.appending(path: "\(name)-\(look).png")))
        }
        XCTAssertNoThrow(try Data(method.utf8).write(to: Self.output.appending(path: "\(name).test")))
    }

    /// An appearance switch can start a moment after it is set, so a capture that still matches
    /// `before` waits on.
    @MainActor
    private func settledScreen(unlike before: Data?) -> Data {
        usleep(500_000)
        var last = XCUIScreen.main.screenshot().pngRepresentation
        let deadline = Date.now.addingTimeInterval(5)
        while Date.now < deadline {
            usleep(300_000)
            let next = XCUIScreen.main.screenshot().pngRepresentation
            if next == last, next != before { return next }
            last = next
        }
        XCTAssertNotEqual(last, before, "the appearance did not change")
        return last
    }
}
