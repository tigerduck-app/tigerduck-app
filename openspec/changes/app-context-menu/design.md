# Design

## Context

See proposal.md for why. Facts that shape the approach, from tests run on the iOS 27 simulator in
`swift/TigerDuckTests/ClassTableClubMenuTests.swift`:

- SwiftUI installs one `UIContextMenuInteraction` on the hosting view, shared by every
  `.contextMenu` on the page (the class table page had exactly one; so did a minimal sample).
- The stray menu appears only when a view whose menu was shown earlier changes its menu items while
  another menu is open. The open menu's list then holds the earlier view's rows (found inside the
  open `_UIContextMenuContainerView`), which UIKit cross-fades in on a device.
- Neither our class table layout (overlay layer, overflowing course faces, `id`, transitions,
  `TimelineView`) nor the `Button` wrapper is needed to reproduce it.
- The app's iOS deployment target is 18.0; `MoodleFileRow.swift` and `BrowserBar.swift` also build
  for macOS. `ClassTableTabBarGestures.swift` already drives its own `UIContextMenuInteraction`,
  and `HostWindow.swift` already reads a SwiftUI view's window through a background UIKit view.

## Goals / Non-Goals

**Goals:**

- An open menu is owned by exactly one view for its whole life, and only UIKit's own presentation
  code touches it.
- Call sites describe rows as values; nothing at a call site knows about UIKit.
- The pressed view's frame and stacking are read from live UIKit layout at press time, so scrolling
  and layout changes need no bookkeeping.

**Non-Goals:**

- Updating an open menu's rows while it is open. No current menu needs it: every row that changes
  state also closes the menu.
- Custom menu visuals; the system menu is drawn as is.

## Decisions

### D1. One app-owned interaction per page, with one anchor view per menu target

Each `.appContextMenu(...)` adds a zero-content UIKit view behind its SwiftUI view (a background
`UIViewRepresentable`, the way `HostWindowReader` reads the window). The anchor holds the menu's
rows and preview shape as its view last rendered them, updated on every SwiftUI update. When the
anchor joins a window it installs, once per page, a `ContextMenuHost` on the root view of the view
controller that shows it (the first view controller up its responder chain), which owns one
`UIContextMenuInteraction` added to that view.

Lost options:
- One interaction on the window: a long press opened no menu (tested on
  iOS 27).
- An interaction on a transparent overlay per view: to receive the long press the overlay must be
  hit-testable, which takes taps and scroll drags from the SwiftUI view under it.
- A `UIHostingController` per menu view, so each gets its own SwiftUI interaction: about 60 hosting
  controllers on the class table, environment and sizing to bridge by hand, and SwiftUI's update
  path stays in charge of open menus.
- Keep `.contextMenu` and remove the triggers (the root `keyWindowChanges` counter, observation
  reads inside menus): any future update brings the bug back.
- Presenting a menu on demand from a long-press recognizer: UIKit has no public API for it.

### D2. The view under the finger is found from the anchors' live frames

On `configurationForMenuAtLocation`, the host asks the window's hit test what is under the finger
and looks only at the anchors inside that view, so a sheet, a bar, a text field or any UIKit control
over the page keeps its own long press. Of this page's anchors there, it keeps those that are
visible (not hidden, alpha above zero) and whose shape, clipped by every clipping ancestor, contains
the point, and picks the last in view order, which is the one drawn on top. The shape decides, not
the frame: conflicting courses' views each cover the whole cell.

Lost options:
- Frames reported through SwiftUI geometry callbacks: every visible row would write on every scroll
  frame, and the copy could lag the screen.
- SwiftUI hit testing: there is no public API to ask which SwiftUI view is under a point.
- The smallest frame: a club activity drawn over a course would lose to the course's one period.
- Registration order: it follows when views appeared, not what is drawn on top.

### D3. The menu is built once, at the press

At the press the host turns the chosen anchor's rows, as its view last rendered them, into a
`UIMenu`. The host never calls `updateVisibleMenu`. Each row's handler captures the values its view
rendered with, so it acts on that view even if the view's data changes before the row is chosen;
the row then runs its own check, as today (for example, deleting a course that is already gone does
nothing).

Lost option: forwarding SwiftUI updates into the open menu, which is the behavior being removed.

### D4. Rows are values, not SwiftUI views

Call sites return `[ContextMenuSection]`; a section has an optional title and rows; a row has a
title, an SF Symbol or a color dot, whether it is destructive, and a handler. A share row (title,
item) comes with the first menu that shares, the browser's, in the second pull request. Untitled
sections render as dividers between groups, titled ones as inline titled sections. The same values
feed the iOS menu, the macOS menu and the VoiceOver actions.

Lost option: keeping `@ViewBuilder` menu content. Turning arbitrary SwiftUI views into `UIMenu`
rows needs SwiftUI's private translation, and three renderings from one view builder would drift.

### D5. The lift preview is a still image of the pressed view, in its shape

The highlight and dismissal previews are one `UITargetedPreview` of a snapshot of the page view's
region under the anchor, with `UIPreviewParameters.visiblePath` set to the call site's shape
(default: the rounded rectangle of the class table's blocks) and the page view as its target
container, so the lift shows exactly the pressed view in its own shape.

Lost options:
- A preview of the page view itself: UIKit hides a preview's view while the menu is open, so the
  whole page would vanish behind the menu.
- A preview of the anchor: it draws nothing; SwiftUI draws the content in the page's layers.
- Rendering the view with `ImageRenderer`: slower, and it drops UIKit-backed content.

### D6. VoiceOver gets the rows as named actions

The modifier adds `.accessibilityActions` built from the same sections, in order, titles as shown,
destructive rows included; a row of a titled section is named with the section's title first.

### D7. macOS renders the same values through SwiftUI

On macOS the modifier renders the sections as SwiftUI buttons inside `.contextMenu`, since AppKit
builds the `NSMenu` on each right-click. This is the one place left that may call `.contextMenu`.
It lands with the class table, since the Mac's course cell shares the class table's menu helper.

### D8. CI keeps it the only way

`tools/check_architecture.py` fails on `.contextMenu` in `swift/` outside `swift/TigerDuck/UI/ContextMenu/`,
naming the modifier. `swift/TigerDuck/AGENTS.md` lists the component as the home for context
menus, and `docs/decisions/` gets an ADR with D1 and the evidence above.

## Risks / Trade-offs

- [The page's interaction could compete with a `UICollectionView`'s own menu interaction, a text
  field's edit menu or the tab bar's interaction] → D2 leaves any UIKit view under the finger alone;
  on-screen tests long-press a `List` row and a text field, and drag from a block, on iOS 27 and
  26.5, and CI's iOS 18 job runs them on iOS 18.6.
- [A menu opens only on the view the modifier is on, where SwiftUI's opened anywhere in a `List`
  row] → a list row's call site makes its content fill the row, as the `List` test does.
- [The preview snapshot of a large page costs memory during the lift] → it covers only the pressed
  view's visible frame.
- [iOS 18 draws menus differently from 26 and 27] → CI's iOS 18 job runs the menu's on-screen
  tests; xs-mac has no iOS 18 runtime.
- [A row acts on data captured at the press, which may be stale] → every handler already re-checks
  its target (D3), as SwiftUI's rows did; a class table course row also does nothing once the
  table shows another term, since the editor acts on the term it shows.
- [A SwiftUI view drawn over an anchor without a menu of its own does not block the anchor's
  menu, because D2 sees only UIKit views] → over the class table's course blocks lie only club blocks,
  whose own menus win, and the now-line, where the course's menu should open; a view that must
  block a menu beneath adds `appContextMenu` with no rows.
- [UIKit on iOS 27 keeps a page whose context menu was shown, SwiftUI's own menus included] →
  the host drops its preview when the menu ends, so the page is freed on iOS 26.5; the leak test
  expects that below iOS 27 and records the iOS 27 case as a known issue.

## Migration Plan

Pull requests in order (tasks.md): the component with the class table moved to it, which fixes the
reported bug; then every other menu and the CI rule. No stored data changes; reverting the pull
requests restores SwiftUI's menus.
