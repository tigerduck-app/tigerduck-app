#if DEBUG && os(iOS)
import SwiftUI

/// What `swift/TigerDuckUITests/` open in place of the app, so the system's own touches reach a
/// piece of it without an account. A run reads and writes nothing of the app's own.
struct UITestFixtureApp: App {
    static let classTableSwitcher = "-classTableSwitcherFixture"
    static let stackedSheets = "-stackedSheetsFixture"
    static let userName = "B11300000"

    static var isRequested: Bool { [classTableSwitcher, stackedSheets].contains(where: isRequested) }

    private static func isRequested(_ fixture: String) -> Bool { ProcessInfo.processInfo.arguments.contains(fixture) }

    var body: some Scene {
        WindowGroup {
            if Self.isRequested(Self.stackedSheets) { StackedSheetsFixture() } else { ClassTableSwitcherFixture() }
        }
    }
}

/// A sheet opened over a pushed page of another, as a common course opens over a member's page.
private struct StackedSheetsFixture: View {
    struct Sheet: Identifiable { let id: String }

    @State private var lower: Sheet? = Sheet(id: "Lower")
    @State private var upper: Sheet?

    var body: some View {
        Color.clear.queuedSheet(item: $lower) { _ in
            FlickedSheet(title: "Lower", path: [1]) {
                Button { upper = Sheet(id: "Upper") } label: { Text(verbatim: "Open upper") }
                    .queuedSheet(item: $upper) { _ in
                        FlickedSheet(title: "Upper") { EmptyView() }
                    }
            }
        }
    }

    private struct FlickedSheet<Pushed: View>: View {
        let title: String
        @State var path: [Int] = []
        @ViewBuilder let pushed: Pushed
        @State private var detent: PresentationDetent = .medium

        var body: some View {
            NavigationStack(path: $path) {
                ScrollView { Text(verbatim: title).frame(maxWidth: .infinity, minHeight: 300) }
                    .courseDetailRootBar()
                    .flickClosesSheet(at: detent)
                    .navigationDestination(for: Int.self) { _ in pushed }
            }
            .flickableDetents(selection: $detent)
        }
    }
}

/// Its people live in a new temporary folder.
private struct ClassTableSwitcherFixture: View {
    @State private var store = Self.store()
    @State private var selection = 1
    @State private var imports = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab(AppFeature.home.tabBarDisplayName, systemImage: AppFeature.home.iconName, value: 0) { Color.clear }
            Tab(AppFeature.classTable.tabBarDisplayName, systemImage: AppFeature.classTable.iconName, value: 1) {
                NavigationStack {
                    ClassTableListView(store: store, userName: UITestFixtureApp.userName)
                        .safeAreaInset(edge: .bottom) {
                            Text(verbatim: "\(store.shownPerson?.nickname ?? UITestFixtureApp.userName) \(imports)")
                                .accessibilityIdentifier("shown")
                        }
                }
            }
            Tab(AppFeature.more.tabBarDisplayName, systemImage: AppFeature.more.iconName, value: 2) { Color.clear }
        }
        .background(
            ClassTableTabBarGestures(
                tabTitle: AppFeature.classTable.tabBarDisplayName,
                isShowingClassTable: selection == 1,
                store: store,
                userName: UITestFixtureApp.userName,
                showClassTable: { selection = 1 }
            )
        )
        .environment(\.requestClassTableShare) { imports += 1 }
    }

    /// Ming and Hua in the rotation, nobody in the long-press menu, and Lin in Other.
    private static func store() -> ImportedClassTableStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ImportedClassTableStore(
            fileURL: folder.appendingPathComponent("imported_class_tables.json"), signedInStudentId: { nil }
        )
        let signIn = AccountSession.school.currentSignIn
        let people = ["Ming", "Hua", "Lin"].enumerated().compactMap { index, name in
            store.add(
                ClassTableShareCode(
                    format: .tigerDuck, studentId: "B1130000\(index + 1)", sharedAt: nil,
                    terms: [ClassTableShareCode.Term(semester: "1151", courseNos: [])]
                ),
                nickname: name, courses: [:], for: signIn
            )
        }
        if let lin = people.last { store.move(lin.id, to: .other, before: nil, for: signIn) }
        return store
    }
}
#endif
