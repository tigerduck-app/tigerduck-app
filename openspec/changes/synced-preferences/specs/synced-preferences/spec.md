# Spec Delta

## Purpose

Which of a student's own choices follow them between their devices as settings documents while
TigerSync is on, and how two devices that changed them apart end up the same.

## ADDED Requirements

### Requirement: Ignored club activities follow the student

While TigerSync is on, a club activity the student ignored on one device SHALL be ignored on their
other devices, and one they stopped ignoring SHALL show again there: stopping is a change with its
own time, not the absence of one. An ignore whose day, in Taipei, passed more than a day ago SHALL
be dropped on every device, and from the stored document with the next change a device writes.
The app SHALL not write the document for an expired ignore alone.

#### Scenario: A new phone
- **WHEN** a student who ignored next Friday's activity of a subscribed club signs in on a new
  phone
- **THEN** that activity is faded there too

#### Scenario: Two devices that disagree on the date
- **WHEN** the phone's date is three days ahead of the tablet's, and an ignore the tablet still
  counts has expired on the phone
- **THEN** the phone does not write the document to remove it, and the two do not write it in and
  out in turn

#### Scenario: Ignored on one device, shown again on another
- **WHEN** the student ignores an activity on the phone at 10:00 and stops ignoring it on the
  tablet at 10:05, both offline, and both then sync
- **THEN** both show the activity as not ignored

### Requirement: Class table display settings follow the student

While TigerSync is on, these settings SHALL be the same on a student's devices: showing periods A
to C, showing the room, pinning today's courses, outlining required courses and the course card's
text size. Each SHALL merge on its own.

#### Scenario: Two settings changed apart
- **WHEN** the phone turns the room off and the tablet turns the outline on, both offline
- **THEN** after both sync, both devices have the room off and the outline on

### Requirement: The home page's layout and the tabs follow the student

While TigerSync is on, the home page's layout SHALL be the same on a student's devices, and so
SHALL the tab bar's tabs on the student's phones and tablets. Each SHALL travel whole, with the
time it was changed, and the later one SHALL win. The Mac's own choice of tabs SHALL stay on the
Mac.

#### Scenario: Reordered on the phone
- **WHEN** the student reorders the home page's sections on the phone
- **THEN** the tablet shows that order after its next sync

#### Scenario: The Mac
- **WHEN** the student changes the phone's tabs
- **THEN** the Mac's tabs do not change

### Requirement: An older app does not overwrite a newer app's layout

A layout SHALL say which version of the layout's format wrote it. A device that reads one written
in a newer format than it knows SHALL keep its own layout on the device and SHALL not write a
layout until it is updated.

#### Scenario: A newer app's section
- **WHEN** a newer version adds a section and syncs, and an older version on another device then
  reorders its sections
- **THEN** the older device's order stays on that device, and the newer device still has its
  section

### Requirement: The later change of each value wins

Each synced value SHALL carry the time the device set it, and when two devices hold different
values the later one SHALL win on both, whichever device syncs first. These are documents the
backend stores without stamping; the rule that an edit is sent with its age is for edits the
backend stamps.

#### Scenario: Either order
- **WHEN** two devices changed the same setting at different times and sync in either order
- **THEN** both end with the value set later

### Requirement: These choices belong to the account

The synced display settings and layouts SHALL be the signed-in student's: another student who
signs in on the device SHALL get their own, and nothing of the earlier student's. A sign-out SHALL
leave them on the device for the same student's return. The values the device had before the update SHALL go
to the student signed in at the update, and to nobody when nobody is signed in then.

#### Scenario: Another student signs in
- **WHEN** student A, who hides the room, signs out and student B signs in on the same phone
- **THEN** B sees B's own setting, or the default, not A's

#### Scenario: The same student signs in again
- **WHEN** A signs out and signs in again on the phone, with TigerSync on or off
- **THEN** A's settings and layouts are as A left them

#### Scenario: Updated while signed out
- **WHEN** A signed out before the update, the app updates with nobody signed in, and B signs in
  afterwards
- **THEN** A's old settings are not sent as B's; B starts from B's own or the defaults

### Requirement: These choices sync only while TigerSync is on

While TigerSync is off the app SHALL neither send nor read these documents, and each device SHALL
keep its own values. Turning TigerSync on SHALL merge the device's values with the backend's.

#### Scenario: Off
- **WHEN** a student with TigerSync off changes the class table's display settings
- **THEN** nothing is sent, and their other devices are unchanged

### Requirement: A value from before the update yields to any timed change

On the first sync after the update, a value the device already had that differs from the default
SHALL be sent as older than every change made after the update, and a value still at its default
SHALL not be sent. Between two devices' values from before the update, the first to sync SHALL
stay.

#### Scenario: Updating two devices
- **WHEN** the phone has the room hidden, the tablet never changed it, and both update and sync
- **THEN** the room stays hidden on the phone and becomes hidden on the tablet

#### Scenario: An old choice against a new one
- **WHEN** the tablet hid the room months ago and stayed offline, the updated phone then shows the
  room again and syncs, and the tablet updates and syncs after that
- **THEN** the room shows on both: the tablet's old choice does not replace the phone's
