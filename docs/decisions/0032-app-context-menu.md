# 0032. Context menus go through the app's own component, not SwiftUI's

Status: accepted

## Context

On iOS, SwiftUI gives every `.contextMenu` in a hosting view one shared `UIContextMenuInteraction`.
Once a view's menu has been shown, a later change to that view's rows is pushed into whatever menu
the interaction is showing, even one opened on another view. On the class table a club activity's
menu turned into a course's menu while open, and its Delete deleted that course. A page of plain
`Text` views with `.contextMenu` in a `ScrollView` reproduces it on iOS 27, without any of the
class table's layout; `swift/TigerDuckTests/ClassTableClubMenuTests.swift` fails on SwiftUI's menus.

## Decision

- A context menu is added with `appContextMenu(isEnabled:preview:peek:_:)`
  (`swift/TigerDuck/UI/ContextMenu/`). Its rows are values (`ContextMenuSection`, `ContextMenuRow`),
  not SwiftUI views.
- On iOS the modifier puts an anchor view behind the view, holding the rows as the view last
  rendered them and its preview shape. One `UIContextMenuInteraction` on the page's view
  controller view finds the anchor drawn on top under the finger and builds that anchor's menu
  once. Nothing changes a menu while it is open.
- The menu lifts a still image of the view, held by the anchor so it follows the view when the
  page scrolls; the view itself is hidden until the menu ends, so the image does not show it behind.
- A view may give a `ContextMenuPeek`, a page shown above the menu in place of the lifted image, as
  a mail row shows its message; a tap on it opens that page. A section with `isIconRow` lays its
  rows side by side as icons. Both exist on iOS only.
- On macOS the modifier renders the same rows through SwiftUI's `.contextMenu`, since AppKit builds
  the menu afresh on each right-click.
- VoiceOver gets the same rows as named actions on the view.

## Alternatives

- Keep `.contextMenu` and remove what changes a shown menu's rows (the key-window counter, store
  reads inside menus): any later change brings the bug back.
- One interaction on the window: a long press opened no menu.
- A hosting controller per menu view: dozens per page on the class table, with environment and
  sizing to bridge by hand, and SwiftUI still updates open menus.

## Consequences

- A menu opens only on the view the modifier is on; a list row's content fills the row.
- A row acts on the values its view rendered at the press; each handler checks its target, as
  before, and the class table editor's delete and ignore take the term the menu showed.
- A SwiftUI view without a menu drawn over a view with one does not block that menu; it adds
  `appContextMenu` with no rows to do so.
- A view made into a picture with `ImageRenderer` sets `hasContextMenus` to false, or the picture has
  a placeholder over each view with a menu.
