#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SharedAssignmentScreenTests {
    @Test("a pen pal's assignment shows its title, when it is due and its description as the text it is", arguments: ClubScreensTests.looks)
    func thePage(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let due = Date(timeIntervalSince1970: 1_797_000_000)
            let assignment = SharedAssignment(
                id: "pen-pal-3", courseNo: "CS1010001", semester: "1151", title: "作業三：二元搜尋樹", due: due,
                description: "請實作二元搜尋樹的插入、刪除與搜尋。\n遲交每日扣 10 分。\n<b>a < b</b> &amp;"
            )
            let view = NavigationStack { SharedAssignmentView(opened: assignment) }
            let window = try ClubScreensTests.show(view, look: look)
            defer { window.isHidden = true }

            for text in ["作業三：二元搜尋樹", String(localized: "assignment_detail_due"), due.absoluteTimeString, "遲交每日扣 10 分。", "<b>a < b</b> &amp;"] {
                try await waitUntil { ClubScreensTests.shows(text, in: window) }
            }
            let language = Bundle.main.preferredLocalizations.first ?? "en"
            window.saveSnapshot(as: "shared-assignment-\(look.testDescription)-\(language)-\(UIDevice.current.systemVersion)")
        }
    }

    @Test("an assignment with no due time and no description shows its title alone")
    func theTitleAlone() async throws {
        try await withAccessibilityAutomation {
            let view = NavigationStack { SharedAssignmentView(opened: SharedAssignment(id: "pen-pal-4", courseNo: "CS1010001", semester: "1151", title: "期末專題提案", due: nil, description: " ")) }
            let window = try ClubScreensTests.show(view, look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }

            try await waitUntil { ClubScreensTests.shows("期末專題提案", in: window) }
            #expect(!ClubScreensTests.shows(String(localized: "assignment_detail_due"), in: window))
        }
    }

    @MainActor
    @Observable
    final class Sharing {
        var isOn = true
    }

    struct Pushed: View {
        let sharing: Sharing
        @State private var path = [SharedAssignment(id: "pen-pal-5", courseNo: "CS1010001", semester: "1151", title: "還開著的作業", due: nil, description: "內文")]

        var body: some View {
            NavigationStack(path: $path) {
                Text(verbatim: "課程")
                    .navigationDestination(for: SharedAssignment.self) { opened in
                        SharedAssignmentView(opened: opened) { sharing.isOn ? $0 : nil }
                    }
            }
        }
    }

    @Test("an open description closes once the pen pal no longer shares the assignment")
    func closesWhenNoLongerShared() async throws {
        try await withAccessibilityAutomation {
            let sharing = Sharing()
            let window = try ClubScreensTests.show(Pushed(sharing: sharing), look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            try await waitUntil { ClubScreensTests.shows("還開著的作業", in: window) }

            sharing.isOn = false

            try await waitUntil { ClubScreensTests.shows("課程", in: window) && !ClubScreensTests.shows("內文", in: window) }
        }
    }
}
#endif
