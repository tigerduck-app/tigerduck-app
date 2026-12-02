# Spec Delta

## Purpose

How a long press, or a right-click on macOS, on a row, cell or block opens that view's own actions,
so an open menu always acts on the view it was opened on and looks like the system's menu.

## ADDED Requirements

### Requirement: A menu shows the pressed view's actions

A long press on a view that offers a context menu SHALL open a menu built from that view's own
actions as they are at the moment of the press. Where views overlap, the menu SHALL belong to the
view drawn on top under the finger.

#### Scenario: A club activity after a course
- **WHEN** the user long-presses a course on the class table, dismisses its menu, then long-presses a club activity on another day
- **THEN** the open menu shows the club's actions only, and no course action

#### Scenario: A block over an empty cell
- **WHEN** the user long-presses a club activity drawn over an empty class table cell
- **THEN** the club's menu opens

### Requirement: An open menu changes only with its own view

While a menu is open, a change to any other view's actions SHALL NOT change the open menu's rows or
their actions. A row SHALL act on the view the menu was opened on, even when that view's data
changed after the menu opened.

#### Scenario: Another course's data changes while a menu is open
- **WHEN** a club's menu is open and a course whose menu was opened earlier gains or loses an action
- **THEN** the open menu keeps the club's rows, and choosing one acts on the club

#### Scenario: Delete from a course menu
- **WHEN** the user opens a course's menu and chooses Delete
- **THEN** that course, and no other, is deleted

### Requirement: Menus keep the system look

A context menu SHALL lift the pressed view in its own shape with the system haptic, and SHALL show
each row's icon or image, destructive rows in red, dividers between groups, and titled inline
sections, as the system menu does, on iOS 18, 26 and 27.

#### Scenario: Two courses in one period
- **WHEN** the user long-presses a cell where two courses conflict
- **THEN** the menu shows one titled section per course, each with its color dot, rename, recolor, assignment and delete rows

#### Scenario: A browser download
- **WHEN** the user long-presses a downloaded file in the browser's downloads list
- **THEN** the menu shows open, share and show in Files, a divider, and remove in red

### Requirement: Long presses do not break taps or scrolling

A view with a context menu SHALL keep its tap action and its scroll view SHALL keep scrolling; only
a press held for the system's long-press time SHALL open the menu.

#### Scenario: Tap a course
- **WHEN** the user taps a course on the class table
- **THEN** the course detail opens and no menu appears

#### Scenario: Scroll from a block
- **WHEN** the user starts a drag on a Moodle file row
- **THEN** the list scrolls and no menu opens

### Requirement: Share rows open the share sheet

A menu row that shares SHALL open the system share sheet for its item after the menu closes.

#### Scenario: Share the page address
- **WHEN** the user long-presses the browser's address bar and chooses Share
- **THEN** the share sheet opens with the page's address

### Requirement: VoiceOver reaches the same actions

Every action a view's context menu offers SHALL also be available to VoiceOver as a named action
on that view, in the menu's order, with the same titles.

#### Scenario: Rename with VoiceOver
- **WHEN** a VoiceOver user focuses a course on the class table and opens the actions rotor
- **THEN** rename, recolor, the assignment action and delete are listed, and choosing rename starts renaming that course

### Requirement: macOS keeps right-click menus

On macOS, a right-click or Control-click on a view that offers a context menu SHALL open the same
rows, built afresh on each click.

#### Scenario: Right-click a course on the Mac
- **WHEN** the user right-clicks a course cell on macOS
- **THEN** the menu shows that course's rename, recolor and delete rows

### Requirement: One way to add a context menu

The iOS and macOS app code SHALL add a context menu only through the app's context menu component;
a SwiftUI context menu added anywhere else SHALL fail the architecture check in CI.

#### Scenario: A new screen adds a SwiftUI context menu
- **WHEN** a pull request adds `.contextMenu` to a view outside the component
- **THEN** `tools/check_architecture.py` fails and names the component to use
