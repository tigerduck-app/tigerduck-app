#if os(iOS)
import SwiftUI
import Testing
import UIKit
import UIKit.UIGestureRecognizerSubclass
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ClassTableSwitcherTests {
    private final class Folder {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClassTableSwitcherTests-\(UUID().uuidString)", isDirectory: true)
        var file: URL { url.appendingPathComponent("imported_class_tables.json") }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private struct People {
        let store: ImportedClassTableStore
        let ming: ImportedPerson
        let hua: ImportedPerson
    }

    private final class Count {
        var value = 0
    }

    private static func code(_ studentId: String) -> ClassTableShareCode {
        ClassTableShareCode(
            format: .tigerDuck, studentId: studentId, sharedAt: nil,
            terms: [ClassTableShareCode.Term(semester: "1151", courseNos: ["CS1010001"])]
        )
    }

    private static func people(_ folder: Folder) throws -> People {
        let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
        let ming = try #require(store.add(code("B11300001"), nickname: "Ming", courses: [:], for: testSignIn))
        let hua = try #require(store.add(code("B11300002"), nickname: "Hua", courses: [:], for: testSignIn))
        return People(store: store, ming: ming, hua: hua)
    }

    @Test("the switcher lists import first, then the user followed by the rotation in its order")
    func rowsInOrder() throws {
        let people = try Self.people(Folder())
        people.store.show(people.hua.id)

        #expect(ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000") == [
            [.importClassTable],
            [
                .user(name: "B11300000", isShown: false),
                .person(id: people.ming.id, nickname: "Ming", isShown: false),
                .person(id: people.hua.id, nickname: "Hua", isShown: true),
            ],
        ])
    }

    @Test("the long-press people follow as a group, and Other last as a submenu, each only with someone in it",
          arguments: [ImportedPerson.Placement.longPressMenu, .other])
    func longPressAndOtherSections(placement: ImportedPerson.Placement) throws {
        let people = try Self.people(Folder())
        let wei = try #require(people.store.add(Self.code("B11300003"), nickname: "Wei", courses: [:], for: testSignIn))
        people.store.move(people.ming.id, to: placement, before: nil, for: testSignIn)
        people.store.show(people.ming.id)

        let ming = ClassTableSwitcherEntry.person(id: people.ming.id, nickname: "Ming", isShown: true)
        let rest: [ClassTableSwitcherEntry] = [
            .user(name: "B11300000", isShown: false),
            .person(id: people.hua.id, nickname: "Hua", isShown: false),
            .person(id: wei.id, nickname: "Wei", isShown: false),
        ]
        #expect(ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000") == [
            [.importClassTable], rest, placement == .other ? [.others([ming])] : [ming],
        ])

        people.store.move(wei.id, to: placement == .other ? .longPressMenu : .other, before: nil, for: testSignIn)
        let wei2 = ClassTableSwitcherEntry.person(id: wei.id, nickname: "Wei", isShown: false)
        #expect(ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000") == [
            [.importClassTable], Array(rest.prefix(2)), placement == .other ? [wei2] : [ming], [.others([placement == .other ? ming : wei2])],
        ])
        #expect(ClassTableSwitcherEntry.others([ming]).title == String(localized: "class_table_list_section_other"))
    }

    @Test("with nobody imported the switcher offers the import and the user's own class table")
    func rowsWithoutPeople() {
        let folder = Folder()
        let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })

        #expect(ClassTableSwitcherEntry.sections(in: store, userName: "B11300000") == [
            [.importClassTable],
            [.user(name: "B11300000", isShown: true)],
        ])
    }

    @Test("the user's row shows the student ID, and Not signed in without one")
    func userRowName() {
        #expect(ClassTableSwitcherEntry.userName(studentId: "B11300000") == "B11300000")
        #expect(ClassTableSwitcherEntry.userName(studentId: nil) == String(localized: "common_not_signed_in"))
        #expect(ClassTableSwitcherEntry.userName(studentId: "") == String(localized: "common_not_signed_in"))
    }

    @Test("a person's row and the user's row show that class table, and the import row asks for the import flow")
    func choosingARow() throws {
        let people = try Self.people(Folder())
        let importRequests = Count()
        let requestImport = { importRequests.value += 1 }

        ClassTableSwitcherEntry.person(id: people.hua.id, nickname: "Hua", isShown: false)
            .choose(in: people.store, requestImport: requestImport)
        #expect(people.store.shownPersonID == people.hua.id)
        ClassTableSwitcherEntry.user(name: "B11300000", isShown: false)
            .choose(in: people.store, requestImport: requestImport)
        #expect(people.store.shownPersonID == nil)
        #expect(importRequests.value == 0)
        ClassTableSwitcherEntry.importClassTable.choose(in: people.store, requestImport: requestImport)
        #expect(importRequests.value == 1)
        #expect(people.store.shownPersonID == nil)
    }

    @Test("the tab bar's menu keeps Add class table farthest from the tab, and Other's people in their order",
          arguments: [true, false])
    func tabMenuOrder(opensUpward: Bool) throws {
        let people = try Self.people(Folder())
        let wei = try #require(people.store.add(Self.code("B11300003"), nickname: "Wei", courses: [:], for: testSignIn))
        let lin = try #require(people.store.add(Self.code("B11300004"), nickname: "Lin", courses: [:], for: testSignIn))
        people.store.move(people.hua.id, to: .longPressMenu, before: nil, for: testSignIn)
        people.store.move(wei.id, to: .other, before: nil, for: testSignIn)
        people.store.move(lin.id, to: .other, before: nil, for: testSignIn)
        people.store.show(lin.id)
        var chosen: [String] = []

        let menu = ClassTableTabBarHandler.menu(
            ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000"),
            opensUpward: opensUpward
        ) { chosen.append($0.title) }

        let sections = menu.children.compactMap { $0 as? UIMenu }
        let titles = sections.map { $0.children.map(\.title) }
        let other = String(localized: "class_table_list_section_other")
        let expected = [[String(localized: "action_scan")], ["B11300000", "Ming"], ["Hua"], [other]]
        #expect(titles == (opensUpward ? expected : expected.reversed().map { $0.reversed() }))
        #expect(sections.count == menu.children.count)
        #expect(sections.allSatisfy { $0.options.contains(.displayInline) })
        let submenu = try #require(sections.flatMap(\.children).compactMap { $0 as? UIMenu }.first)
        #expect(!submenu.options.contains(.displayInline))
        let others = submenu.children.compactMap { $0 as? UIAction }
        #expect(others.map(\.title) == ["Wei", "Lin"])
        #expect(others.filter { $0.state == .on }.map(\.title) == ["Lin"])
        let actions = sections.flatMap(\.children).compactMap { $0 as? UIAction }
        #expect(actions.filter { $0.state == .on }.isEmpty)

        others.first?.performWithSender(nil, target: nil)
        #expect(chosen == ["Wei"])
    }

    private struct Tabs: View {
        let store: ImportedClassTableStore
        var quickActions: [TabBarQuickAction] = []
        @State private var selection = 1

        var body: some View {
            TabView(selection: $selection) {
                Tab("Home", systemImage: "house", value: 0) { Text(verbatim: "home") }
                Tab("Class table", systemImage: "tablecells", value: 1) { Text(verbatim: "class table") }
                Tab("More", systemImage: "ellipsis", value: 2) { Text(verbatim: "more") }
            }
            .background(
                ClassTableTabBarGestures(
                    tabTitle: "Class table",
                    isShowingClassTable: selection == 1,
                    store: store,
                    userName: "B11300000",
                    showClassTable: { selection = 1 },
                    quickActions: quickActions
                )
            )
        }
    }

    private struct Hosted {
        let window: UIWindow
        let handler: ClassTableTabBarHandler
        let bar: UIView
        let tab: CGRect
    }

    private func host(
        _ store: ImportedClassTableStore, width: CGFloat? = nil, look: ClubScreensTests.Look? = nil,
        requestImport: @escaping () -> Void = {}, requestShare: (() -> Void)? = nil,
        quickActions: [TabBarQuickAction] = []
    ) async throws -> Hosted {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        if let width { window.frame.size.width = width }
        if let look {
            window.overrideUserInterfaceStyle = look.style
            window.traitOverrides.preferredContentSizeCategory = look.textSize
        }
        window.rootViewController = UIHostingController(
            rootView: Tabs(store: store, quickActions: quickActions)
                .environment(\.requestClassTableImport, requestImport)
                .environment(\.requestClassTableShare, requestShare)
        )
        window.makeKeyAndVisible()
        try await waitUntil { Self.finder(in: window)?.handler.classTableTabFrame() != nil }
        let handler = try #require(Self.finder(in: window)?.handler)
        return Hosted(
            window: window,
            handler: handler,
            bar: try #require(handler.bar),
            tab: try #require(handler.classTableTabFrame())
        )
    }

    private static func finder(in view: UIView) -> TabBarFinder? {
        if let finder = view as? TabBarFinder { return finder }
        return view.subviews.lazy.compactMap { finder(in: $0) }.first
    }

    private static func neighbour(of tab: CGRect) -> CGPoint {
        CGPoint(x: tab.midX - tab.width, y: tab.midY)
    }

    @Test("the gestures go on the bar that shows the tabs, at the bottom on iPhone and on top on iPad")
    func gesturesOnTheShownBar() async throws {
        let people = try Self.people(Folder())
        let hosted = try await host(people.store)
        defer { hosted.window.hideClosingMenus() }

        #expect(hosted.bar.window === hosted.window)
        let barFrame = hosted.bar.convert(hosted.bar.bounds, to: hosted.window)
        if UIDevice.current.userInterfaceIdiom == .pad {
            #expect(barFrame.midY < hosted.window.bounds.midY)
        } else {
            #expect(hosted.bar is UITabBar)
            #expect(barFrame.midY > hosted.window.bounds.midY)
        }
        #expect(hosted.bar.interactions.contains { $0 is UIContextMenuInteraction })
    }

    @Test("the tab bar's Import asks the presenter of its own window, so another window opens nothing")
    func importStaysInItsWindow() async throws {
        let people = try Self.people(Folder())
        let here = Count()
        let elsewhere = Count()
        let hosted = try await host(people.store, requestImport: { here.value += 1 })
        defer { hosted.window.hideClosingMenus() }
        let other = try await host(people.store, requestImport: { elsewhere.value += 1 })
        defer { other.window.hideClosingMenus() }

        ClassTableSwitcherEntry.importClassTable.choose(in: people.store, requestImport: hosted.handler.actions.requestImport)

        #expect(here.value == 1)
        #expect(elsewhere.value == 0)
    }

    @Test("the long press opens the switcher on the class table tab and on no other")
    func longPressOnlyOnTheClassTableTab() async throws {
        let people = try Self.people(Folder())
        let hosted = try await host(people.store)
        defer { hosted.window.hideClosingMenus() }
        let interaction = try #require(hosted.bar.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)

        let onTab = hosted.handler.contextMenuInteraction(
            interaction, configurationForMenuAtLocation: CGPoint(x: hosted.tab.midX, y: hosted.tab.midY)
        )
        #expect(onTab?.preferredMenuElementOrder == .fixed)
        #expect(hosted.handler.contextMenuInteraction(
            interaction, configurationForMenuAtLocation: Self.neighbour(of: hosted.tab)
        ) == nil)
    }

    @Test("a long press on another tab offers that tab's one action, anchored on that tab")
    func longPressOnAnotherTabOffersItsAction() async throws {
        let people = try Self.people(Folder())
        let opened = Count()
        let settings = TabBarQuickAction(tabTitle: "More", title: "Settings", symbol: "gearshape") { opened.value += 1 }
        let hosted = try await host(people.store, quickActions: [settings])
        defer { hosted.window.hideClosingMenus() }
        let interaction = try #require(hosted.bar.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)
        let more = try #require(hosted.handler.frame(ofTabTitled: "More"))

        let configuration = try #require(hosted.handler.contextMenuInteraction(
            interaction, configurationForMenuAtLocation: CGPoint(x: more.midX, y: more.midY)
        ))
        let preview = try #require(hosted.handler.contextMenuInteraction(
            interaction, configuration: configuration, highlightPreviewForItemWithIdentifier: configuration.identifier
        ))

        #expect(preview.target.center.x == more.midX)
        let menu = ClassTableTabBarHandler.menu(settings)
        #expect(menu.children.map(\.title) == ["Settings"])
        (menu.children.first as? UIAction)?.performWithSender(nil, target: nil)
        try await waitUntil { opened.value == 1 }
        #expect(hosted.handler.contextMenuInteraction(
            interaction, configurationForMenuAtLocation: Self.neighbour(of: hosted.tab)
        ) == nil, "Home has no action here")
    }

    @Test("the class table tab's menu starts with Share class table while someone is signed in, and without it otherwise")
    func tabMenuSharesTheClassTable() throws {
        let people = try Self.people(Folder())
        let shared = Count()

        let signedIn = ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000", first: .shareClassTable)
        #expect(signedIn.first == [.shareClassTable])
        #expect(ClassTableSwitcherEntry.shareClassTable.title == String(localized: "class_table_share"))
        ClassTableSwitcherEntry.shareClassTable.choose(in: people.store, requestImport: {}, requestShare: { shared.value += 1 })
        #expect(shared.value == 1)

        let signedOut = ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000", first: nil)
        #expect(signedOut == Array(signedIn.dropFirst()))
    }

    @Test("the long press's preview is clear and has no height, on the tab's edge that faces the menu")
    func longPressPreviewHasNoPlatter() async throws {
        let people = try Self.people(Folder())
        let hosted = try await host(people.store)
        defer { hosted.window.hideClosingMenus() }
        let interaction = try #require(hosted.bar.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)
        let configuration = try #require(hosted.handler.contextMenuInteraction(
            interaction, configurationForMenuAtLocation: CGPoint(x: hosted.tab.midX, y: hosted.tab.midY)
        ))
        let edge = UIDevice.current.userInterfaceIdiom == .pad ? hosted.tab.maxY : hosted.tab.minY

        let previews = [
            hosted.handler.contextMenuInteraction(
                interaction, configuration: configuration, highlightPreviewForItemWithIdentifier: configuration.identifier
            ),
            hosted.handler.contextMenuInteraction(
                interaction, configuration: configuration, dismissalPreviewForItemWithIdentifier: configuration.identifier
            ),
        ]
        for preview in previews {
            let preview = try #require(preview)
            #expect(preview.size == CGSize(width: hosted.tab.width, height: 0))
            #expect(preview.target.container === hosted.bar)
            #expect(preview.target.center == CGPoint(x: hosted.tab.midX, y: edge))
            #expect(preview.parameters.backgroundColor == .clear)
            #expect(preview.parameters.shadowPath?.isEmpty == true)
        }
    }

    @Test("a double tap on the class table tab cycles user, people, user, only when it was showing")
    func doubleTapCycles() async throws {
        let people = try Self.people(Folder())
        let hosted = try await host(people.store)
        defer { hosted.window.hideClosingMenus() }
        let center = CGPoint(x: hosted.tab.midX, y: hosted.tab.midY)

        hosted.handler.doubleTapped(at: center, startedOnClassTable: false)
        #expect(people.store.shownPersonID == nil)

        hosted.handler.doubleTapped(at: center, startedOnClassTable: true)
        #expect(people.store.shownPersonID == people.ming.id)
        hosted.handler.doubleTapped(at: center, startedOnClassTable: true)
        #expect(people.store.shownPersonID == people.hua.id)
        hosted.handler.doubleTapped(at: center, startedOnClassTable: true)
        #expect(people.store.shownPersonID == nil)

        hosted.handler.doubleTapped(at: Self.neighbour(of: hosted.tab), startedOnClassTable: true)
        #expect(people.store.shownPersonID == nil)
    }

    @Test("a double tap over 1.5 s after the last goes back to the class table before; quicker ones step through the list")
    func doubleTapGoesBackAfterAPause() async throws {
        let people = try Self.people(Folder())
        let hosted = try await host(people.store)
        defer { hosted.window.hideClosingMenus() }
        let center = CGPoint(x: hosted.tab.midX, y: hosted.tab.midY)
        let start = ContinuousClock.now
        people.store.show(people.ming.id)
        people.store.show(people.hua.id)

        hosted.handler.doubleTapped(at: center, startedOnClassTable: true, now: start)
        #expect(people.store.shownPersonID == people.ming.id)
        hosted.handler.doubleTapped(at: center, startedOnClassTable: true, now: start + .milliseconds(1500))
        #expect(people.store.shownPersonID == people.hua.id)
        hosted.handler.doubleTapped(at: center, startedOnClassTable: true, now: start + .milliseconds(3100))
        #expect(people.store.shownPersonID == people.ming.id)
        hosted.handler.doubleTapped(at: center, startedOnClassTable: true, now: start + .seconds(8))
        #expect(people.store.shownPersonID == people.hua.id)
    }

    @Test("the double tap lets every tap through at once, so a single tap still switches tabs at once")
    func doubleTapDelaysNothing() async throws {
        let people = try Self.people(Folder())
        let hosted = try await host(people.store)
        defer { hosted.window.hideClosingMenus() }

        let recognizer = try #require(hosted.bar.gestureRecognizers?.compactMap { $0 as? ClassTableTabDoubleTap }.first)
        #expect(recognizer.numberOfTapsRequired == 2)
        #expect(!recognizer.delaysTouchesBegan)
        #expect(!recognizer.delaysTouchesEnded)
        #expect(!recognizer.cancelsTouchesInView)
    }

    @Test("the double tap keeps whether the class table showed at its first tap, until it resets")
    func doubleTapRemembersItsFirstTap() {
        let recognizer = ClassTableTabDoubleTap(target: nil, action: nil)
        var showing = false
        recognizer.isShowingClassTable = { showing }

        recognizer.touchesBegan([], with: UIEvent())
        showing = true
        recognizer.touchesBegan([], with: UIEvent())
        #expect(!recognizer.startedOnClassTable)

        recognizer.reset()
        recognizer.touchesBegan([], with: UIEvent())
        #expect(recognizer.startedOnClassTable)
    }

    @Test("someone else's menu has the screenshot and calendar exports, rename and remove, and nothing else")
    func otherPersonMenu() {
        #expect(ClassTableOtherPersonAction.sections(isPenPal: false) == [
            [.exportScreenshot, .exportCalendar], [.rename, .remove],
        ])
        #expect(ClassTableOtherPersonAction.sections(isPenPal: false).joined().map(\.title) == [
            String(localized: "class_table_export_screenshot"),
            String(localized: "class_table_export_ics"),
            String(localized: "class_table_rename_title"),
            String(localized: "class_table_remove"),
        ])
        #expect(ClassTableOtherPersonAction.sections(isPenPal: false).joined().filter { $0.role == .destructive } == [.remove])
        #expect(ClassTableOtherPersonAction.sections(isPenPal: true).last == [.rename, .endPenPal])
        #expect(ClassTableOtherPersonAction.endPenPal.title == String(localized: "pen_pal_end"))
        #expect(ClassTableOtherPersonAction.endPenPal.role == .destructive)
    }

    private struct CourseCells: View {
        static let rename = [ContextMenuSection(rows: [ContextMenuRow("Rename", systemImage: "pencil") {}])]

        var body: some View {
            VStack(spacing: 0) {
                Color.blue.frame(height: 200)
                    .appContextMenu(isEnabled: true) { Self.rename }
                Color.red.frame(height: 200)
                    .appContextMenu(isEnabled: false) { Self.rename }
            }
            .ignoresSafeArea()
        }
    }

    @Test("a long press on a course of someone else's class table opens no menu")
    func noCourseMenuOnAnotherTable() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 400)
        window.rootViewController = UIHostingController(rootView: CourseCells())
        window.makeKeyAndVisible()
        defer { window.hideClosingMenus() }
        let page = try #require(window.rootViewController?.view)
        try await waitUntil { page.interactions.contains { $0 is UIContextMenuInteraction } }
        let menus = try #require(page.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)
        let menu = { (point: CGPoint) in menus.delegate?.contextMenuInteraction(menus, configurationForMenuAtLocation: point) }

        try await waitUntil { menu(CGPoint(x: 195, y: 100)) != nil }
        #expect(menu(CGPoint(x: 195, y: 300)) == nil)
    }

    /// Ming in the rotation, Hua in the long-press menu, and Wei and Lin in Other.
    private static func everyPlacement(_ folder: Folder, names: [String] = ["Ming", "Hua", "Wei", "Lin"]) throws -> ImportedClassTableStore {
        let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
        let ids = try names.enumerated().map { index, name in
            try #require(store.add(code("B1130000\(index + 1)"), nickname: name, courses: [:], for: testSignIn)).id
        }
        store.move(ids[1], to: .longPressMenu, before: nil, for: testSignIn)
        store.move(ids[2], to: .other, before: nil, for: testSignIn)
        store.move(ids[3], to: .other, before: nil, for: testSignIn)
        return store
    }

    private static func menuItem(_ label: String, in window: UIWindow) -> NSObject? {
        exposedAccessibilityElements(in: window).first { $0.accessibilityLabel == label && $0.accessibilityTraits.contains(.button) }
    }

    private static func center(of item: NSObject, in window: UIWindow) -> CGPoint {
        let frame = item.accessibilityFrame
        return window.convert(CGPoint(x: frame.midX, y: frame.midY), from: window.screen.coordinateSpace)
    }

    private func pressTab(_ hosted: Hosted, until label: String) async throws -> (Finger, CGPoint) {
        let start = hosted.bar.convert(CGPoint(x: hosted.tab.midX, y: hosted.tab.midY), to: hosted.window)
        let finger = try Finger(in: hosted.window)
        try finger.down(at: start)
        try await waitUntil(timeout: .seconds(10)) { Self.menuItem(label, in: hosted.window) != nil }
        return (finger, start)
    }

    @Test("a finger that presses the tab, slides onto an item and lifts there runs it, inside Other too",
          arguments: ["share", "Ming", "Hua", "Lin"])
    func pressSlideAndLift(target: String) async throws {
        try await withAccessibilityAutomation {
            let store = try Self.everyPlacement(Folder())
            let shares = Count()
            let hosted = try await host(store, requestShare: { shares.value += 1 })
            defer { hosted.window.hideClosingMenus() }
            let other = String(localized: "class_table_list_section_other")
            let first = target == "share" ? String(localized: "class_table_share") : target == "Lin" ? other : target

            let (finger, start) = try await pressTab(hosted, until: first)
            var at = Self.center(of: try #require(Self.menuItem(first, in: hosted.window)), in: hosted.window)
            try await finger.slide(from: start, to: at, steps: 16)
            if target == "Lin" {
                try await waitUntil(timeout: .seconds(10)) { Self.menuItem("Lin", in: hosted.window) != nil }
                try await Task.sleep(for: .milliseconds(500))
                let lin = Self.center(of: try #require(Self.menuItem("Lin", in: hosted.window)), in: hosted.window)
                try await finger.slide(from: at, to: lin, steps: 12)
                at = lin
            }
            try await Task.sleep(for: .milliseconds(300))
            try finger.up(at: at)

            if target == "share" {
                try await waitUntil(timeout: .seconds(5)) { shares.value == 1 }
                #expect(store.shownPersonID == nil)
            } else {
                try await waitUntil(timeout: .seconds(5)) { store.shownPerson?.nickname == target }
                #expect(shares.value == 0)
            }
        }
    }

    @Test("the tab's menu with long nicknames, at both phone widths and in each look",
          arguments: ClubScreensTests.looks, [CGFloat(375), 402])
    func menuSnapshots(look: ClubScreensTests.Look, width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let names = ["Wolfeschlegelsteinhausenbergerdorff from the Club", "王小明的室友兼社團學長兼家教學生", "Wei", "Lin"]
            let store = try Self.everyPlacement(Folder(), names: names)
            let hosted = try await host(store, width: width, look: look, requestShare: {})
            defer { hosted.window.hideClosingMenus() }

            let (finger, start) = try await pressTab(hosted, until: names[1])
            try await Task.sleep(for: .milliseconds(600))
            let language = Bundle.main.preferredLocalizations.first ?? "en"
            hosted.window.saveSnapshot(
                as: "class-table-menu-\(look.testDescription)-\(Int(width))-\(language)-\(UIDevice.current.systemVersion)"
            )
            #expect(Self.menuItem(String(localized: "class_table_share"), in: hosted.window) != nil)
            try finger.up(at: start)
        }
    }
}
#endif
