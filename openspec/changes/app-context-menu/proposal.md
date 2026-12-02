# Proposal

## Why

On the class table, long-pressing a club activity after long-pressing a course opened the club's
menu, which then turned into the course's menu while it was still open; choosing Delete deleted
that course. The cause is SwiftUI, not our layout: SwiftUI gives every `.contextMenu` in a hosting
view one shared `UIContextMenuInteraction`, and once a view's menu has been shown, a later change to
that view's menu items is pushed into whatever menu the interaction is showing, even one opened on
another view. A page of plain `Text` views with `.contextMenu` in a `ScrollView` reproduces it on
iOS 27, so any page with several context menus whose items change can show one view's actions on
another. The owner chose to replace SwiftUI's context menus app-wide with our own component instead
of patching the triggers.

## What Changes

- Add an app-owned context menu component for iOS: a view modifier that registers the view, and
  one `UIContextMenuInteraction` per window that, on a long press, finds the registered view under
  the finger and builds that view's menu once. No other view can change an open menu.
- The menu keeps the system look: lift preview in the view's own shape, haptic, icons, destructive
  rows in red, dividers, titled inline sections, images such as the conflict menu's color dots, and
  a share row that opens the share sheet.
- VoiceOver users reach the same items as accessibility actions on the view.
- Move the 10 iOS menus to it: the class table's course, conflict and club blocks
  (`courseEditMenu`), Moodle file and link rows, Moodle discussions, Moodle grades, browser
  downloads and the browser address bar.
- On macOS the same menu items render through SwiftUI's `.contextMenu`, which AppKit builds afresh
  on every right-click; the two macOS-only menus (`MacAssignmentsList`, `MacClassTableCourseCell`)
  move to the shared item model too.
- `tools/check_architecture.py` fails a pull request that adds a SwiftUI `.contextMenu` outside the
  component.

Out of scope:

- New menu items. The club menu's Ignore activity and Unsubscribe rows ship in their own pull
  request on top of this component.
- Menus that are not context menus: `Menu` buttons, toolbar menus, the text edit menu, and the
  class table tab bar's own `UIContextMenuInteraction` (`ClassTableTabBarGestures`), which already
  builds its menu per presentation.
- Swipe actions, which do not share the interaction.
- Reporting the bug to Apple; that is a separate Feedback with the minimal sample, and the
  component stays even after a fix ships, since iOS 18 stays supported.

## Capabilities

### New Capabilities

- `context-menus`: how a long press or right-click on a view opens that view's own actions, what an
  open menu may and may not change, its look, and how VoiceOver reaches the same actions.

### Modified Capabilities

None.

## Impact

- New: `swift/TigerDuck/UI/ContextMenu/` (modifier, item model, window interaction host, macOS
  rendering).
- Changed: `swift/TigerDuck/Features/ClassTable/Sharing/ClassTableSwitcher.swift`
  (`courseEditMenu`), `TimetableCourseMenu.swift`, `TimetableSoloCell.swift`,
  `ConflictLanesView.swift`, `ConflictPairView.swift`, `TimetableClubBlock.swift`,
  `MoodleFileRow.swift`, `MoodleDiscussionsView.swift`, `MoodleGradesView.swift`,
  `BrowserDownloadsView.swift`, `BrowserBar.swift`, `Platform/Mac/MacAssignmentsList.swift`,
  `Platform/Mac/MacClassTableCourseCell.swift`.
- Tooling: `tools/check_architecture.py` and its tests; `swift/TigerDuck/AGENTS.md` lists the
  component as the home for context menus; an ADR in `docs/decisions/` records why SwiftUI's
  `.contextMenu` is not used.
- Tests: on-screen tests in `swift/TigerDuckTests/` replace the probes in
  `ClassTableClubMenuTests.swift`; no network, no new dependency.
- Android and the backend are unaffected.
