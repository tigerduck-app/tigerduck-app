#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct EmptyClassroomLayoutTests {
    private static let rowWidth: CGFloat = 375 - 2 * TigerDuckTheme.Spacing.lg
    private static let barWidth: CGFloat = 80

    private static func fixedWidth(_ view: some View, at size: DynamicTypeSize) -> CGFloat {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size))
        return host.sizeThatFits(in: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude)).width
    }

    @Test("a room's row leaves the bar room at every accessibility size", arguments: [
        DynamicTypeSize.accessibility1, .accessibility3, .accessibility5,
    ])
    func roomRowFits(size: DynamicTypeSize) {
        let room = RoomUsage(room: "HHC-A304", slots: Array(repeating: .free, count: 14))
        let row = RoomRow(room: room, period: 2, ended: 0, policy: VisualStylePolicy(preset: .default), onRoom: { _ in })

        #expect(Self.fixedWidth(row, at: size) <= Self.rowWidth - Self.barWidth)
    }

    private static func model(siteFailed: Bool, in session: AccountSession) async -> EmptyClassroomViewModel {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let url = URL(string: "https://cour01.stub.invalid/\(UUID().uuidString)/classroom_usecondition.aspx")!
        let service = ClassroomUsageService(session: URLSession(configuration: config), queryURL: url, signIn: { _, _ in true })
        if siteFailed {
            for _ in 0..<4 {
                SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(ClassroomPageFixtures.errorPage.utf8)), for: url)
            }
            _ = try? await service.usage(
                on: Date(), isToday: true, force: true,
                credentials: .init(
                    studentId: "B00000000", password: "not-a-password", signIn: session.signIns.currentSignIn
                )
            )
        }
        let loader = EmptyClassroomLoader(service: service)
        loader.noteSiteStatus()
        return EmptyClassroomViewModel(
            calendar: EmptyClassroomCalendar(
                holidays: { _ in [] }, isInSession: { _ in true }, isClassDay: { _ in true }, courses: { [] }, rawRoom: { $0 }
            ),
            loader: loader
        )
    }

    private static func titleBarFrames(
        showsStatus: Bool, siteFailed: Bool = true, size: DynamicTypeSize = .large
    ) async throws -> (title: CGRect, dot: CGRect?, menu: CGRect?) {
        let session = AccountSession()
        let model = await model(siteFailed: siteFailed, in: session)
        #expect(model.siteStatus == (siteFailed ? .failed : .unknown))
        defer { withExtendedLifetime(session) {} }
        return try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            let page = NavigationStack {
                Color.clear
                    .pageHeading(String(localized: "feature_empty_classroom"))
                    .toolbar { EmptyClassroomToolbar(viewModel: model, showsStatus: showsStatus, showsBrowser: true) }
            }
            let host = UIHostingController(rootView: page.environment(\.dynamicTypeSize, size))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }

            let title = String(localized: "feature_empty_classroom")
            try await waitUntil { accessibilityElement(labeled: title, in: host.view) != nil }
            let titleFrame = try #require(accessibilityElement(labeled: title, in: host.view)).accessibilityFrame
            let dot = accessibilityElement(labeled: SyncStatusDot.statusText(model.siteStatus), in: host.view)
            let menu = accessibilityElement(labeled: String(localized: "action_more_actions"), in: host.view)
            return (titleFrame, dot?.accessibilityFrame, menu?.accessibilityFrame)
        }
    }

    @Test("the title sits at the bar's leading margin in the pages' title size, and the site's dot beside the menu at its trailing end")
    func titleBar() async throws {
        let frames = try await Self.titleBarFrames(showsStatus: true)
        let dot = try #require(frames.dot)
        let menu = try #require(frames.menu)
        let titleHeight = UIHostingController(
            rootView: Text(String(localized: "feature_empty_classroom")).font(TigerDuckTheme.Typography.title)
        ).sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).height

        #expect(frames.title.minX >= 8 && frames.title.minX <= 24, "\(frames.title)")
        #expect(abs(frames.title.height - titleHeight) <= 1)
        #expect(menu.maxX <= 375 && menu.maxX >= 375 - 24, "\(menu)")
        #expect(dot.maxX <= menu.minX)
        #expect(abs(dot.midY - menu.midY) <= 1)
        #expect(abs(frames.title.midY - menu.midY) <= 2)
    }

    @Test("signed out the header has no dot")
    func titleBarSignedOut() async throws {
        #expect(try await Self.titleBarFrames(showsStatus: false).dot == nil)
    }

    @Test("the header has no dot until the site fails")
    func titleBarWithoutAFailure() async throws {
        #expect(try await Self.titleBarFrames(showsStatus: true, siteFailed: false).dot == nil)
    }

    @Test("at the largest text sizes the title stays clear of the dot and on screen", arguments: [
        DynamicTypeSize.accessibility3, .accessibility5,
    ])
    func titleBarFits(size: DynamicTypeSize) async throws {
        let frames = try await Self.titleBarFrames(showsStatus: true, size: size)
        let dot = try #require(frames.dot)
        let menu = try #require(frames.menu)

        #expect(frames.title.maxX <= dot.minX)
        #expect(dot.maxX <= menu.minX)
        #expect(menu.maxX <= 375)
    }
}
#endif
