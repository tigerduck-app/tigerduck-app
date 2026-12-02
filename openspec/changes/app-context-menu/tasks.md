# Tasks

Builds and tests run on xs-mac through `remote-xcb` (`phone`, `mac`, `ui`, `raw` with
`.remote/phone26.id` for iOS 26.5). xs-mac has no iOS 18 runtime; CI's iOS 18 job runs the menu's
on-screen suites. On-screen tests follow the `writing-tests` skill.

## 1. Pull request 1: the component, with the class table on it (fixes the reported bug)

- [x] 1.1 Turn the probe in `swift/TigerDuckTests/ClassTableClubMenuTests.swift` into a red test of the spec scenario "Another course's data changes while a menu is open": long-press a course, dismiss, long-press a club, change that course's assignment state, and expect no course row anywhere in the open menu's views; verify it fails on `origin/dev` with `"$X" <wt> phone ClassTableClubMenuTests`
- [x] 1.2 Add the row model (`ContextMenuSection`, `ContextMenuRow` with a symbol or a color dot) in `swift/TigerDuck/UI/ContextMenu/` with unit tests that it flattens to the VoiceOver action list in menu order and turns each section into an inline group, titled when the section is; verify with `"$X" <wt> phone ContextMenuItemTests`
- [x] 1.3 Add the anchor view, the per-page `ContextMenuHost` and the `.appContextMenu(isEnabled:preview:_:)` modifier per design D1-D3 and D5-D6; verify with `ContextMenuScreenTests` that long-presses two anchored views in a `ScrollView` open each one's own rows, a tap on each still runs its tap action, and VoiceOver lists the rows as actions
- [x] 1.4 Cover the risks of D2 in the same on-screen suite: a long press on a `List` row opens its menu, a long press in a `TextField` opens no app menu, and a drag that starts on a block scrolls; add the suites to CI's on-screen list and its iOS 18 job; verify on iOS 27, on 26.5 (`raw` with `.remote/phone26.id`) and in CI's iOS 18 job
- [x] 1.5 Move `courseEditMenu` and its callers (`TimetableSoloCell`, `ConflictLanesView`, `ConflictPairView`, `TimetableClubBlock`, `TimetableCourseMenu`, and the Mac's `MacClassTableCourseCell` with the macOS rendering of D7) to the component, keeping the conflict menu's titled sections and color dots; verify 1.1 turns green and every class table and club suite passes with `"$X" <wt> phone`
- [x] 1.6 Check the lift preview and menu look on the class table (a course, a club, a conflict) in light and dark at 375 pt and on iPad, against today's menus; verify by the saved screenshots on iOS 27, on 26.5 and on the iPad Pro 11-inch simulator
- [x] 1.7 Add the ADR (`docs/decisions/0032-app-context-menu.md`) with D1 and the evidence, and list the component in `swift/TigerDuck/AGENTS.md`; verify `tools/check_comments.py check --base origin/dev` and `tools/check_architecture.py` pass
- [x] 1.8 Run the full phone suite, the Watch suite and the macOS build; run `tools/check_macos_sources.py --write` for the new files; follow the `review-before-push` skill; verify every result line in the PR body

## 2. Pull request 2: every other menu and the CI rule

- [ ] 2.1 Add the share row (D4), then move `MoodleFileRow` (file and link rows), `MoodleDiscussionsView`, `MoodleGradesView`, `BrowserDownloadsView` and the browser address menu (its `ShareLink` becomes a share row) to the component, each list row's content filling its row; verify their existing suites and a new on-screen test that the downloads menu shows open, share, show in Files, a divider and remove in red
- [ ] 2.2 Move `MacAssignmentsList` to the row model; verify `"$X" <wt> mac` builds
- [ ] 2.3 Make `tools/check_architecture.py` fail on `.contextMenu` outside `swift/TigerDuck/UI/ContextMenu/`, with a case in `tools/test_check_architecture.py`; verify the tools' unit tests pass and that no other `.contextMenu` remains (`git grep -n '\.contextMenu' swift/`)
- [ ] 2.4 Run the full phone suite, the iOS 26.5 on-screen suites and the macOS build; follow `review-before-push`; verify every result line in the PR body

## Workflow follow-up

- The club menu's Ignore activity and Unsubscribe rows land in their own pull request on top of pull request 1.
- File an Apple Feedback with the minimal SwiftUI sample.
- Archive the change with `openspec archive app-context-menu` after pull request 2 merges.
