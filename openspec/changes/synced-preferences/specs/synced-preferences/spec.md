# Spec Delta

## Purpose

Which of a student's own choices follow them between their devices as settings documents while
TigerSync is on, and how two devices that changed them apart end up the same.

## ADDED Requirements

### Requirement: Ignored club activities follow the student

While TigerSync is on, a club activity the student ignored on one device SHALL be ignored on their
other devices, and one they stopped ignoring SHALL show again there: stopping is a change with its
own time, not the absence of one. An ignore whose day, in Taipei, has passed SHALL be dropped on
every device and from the document.

#### Scenario: A new phone
- **WHEN** a student who ignored next Friday's activity of a subscribed club signs in on a new
  phone
- **THEN** that activity is faded there too

#### Scenario: Ignored on one device, shown again on another
- **WHEN** the student ignores an activity on the phone at 10:00 and stops ignoring it on the
  tablet at 10:05, both offline, and both then sync
- **THEN** both show the activity as not ignored

### Requirement: Skipped class days follow the student

While TigerSync is on, a class day the student skipped for a course SHALL be skipped on their
other devices, by course number, term and day, and SHALL be restored there when the student
restores it.

#### Scenario: Skipped on the phone
- **WHEN** the student skips CS3001301 on 2026-12-18 on the phone
- **THEN** the tablet's class table, widgets and Live Activity leave that meeting out after its
  next sync

#### Scenario: Two different days
- **WHEN** the phone skips the 18th and the tablet the 25th while both are offline
- **THEN** after both sync, both days are skipped on both

### Requirement: Class table display settings follow the student

While TigerSync is on, these settings SHALL be the same on a student's devices: showing periods A
to C, showing the room, pinning today's courses, outlining required courses and the course card's
text size. Each SHALL merge on its own.

#### Scenario: Two settings changed apart
- **WHEN** the phone turns the room off and the tablet turns the outline on, both offline
- **THEN** after both sync, both devices have the room off and the outline on

### Requirement: The home page's sections and the tabs follow the student

While TigerSync is on, the order and visibility of the home page's sections SHALL be the same on a
student's devices, and so SHALL the tab bar's tabs on the student's phones and tablets. The Mac's
own choice of tabs SHALL stay on the Mac. A section or tab one device does not know SHALL be kept
for the devices that do.

#### Scenario: A newer app's section
- **WHEN** a newer version adds a section and syncs, and an older version on another device
  reorders the sections it knows
- **THEN** the newer device still has its section after the next sync

#### Scenario: The Mac
- **WHEN** the student changes the phone's tabs
- **THEN** the Mac's tabs do not change, and it keeps the phone's tabs in the document for the phone

### Requirement: The later change of each value wins

Each synced value SHALL carry the time it was set, and when two devices hold different values the
later one SHALL win on both, whichever device syncs first.

#### Scenario: Either order
- **WHEN** two devices changed the same setting at different times and sync in either order
- **THEN** both end with the value set later

### Requirement: These choices belong to the account

The synced display settings and layouts SHALL be the signed-in student's: another student who
signs in on the device SHALL get their own, and the values the device had before the update SHALL
go to the student signed in at the update.

#### Scenario: Another student signs in
- **WHEN** student A, who hides the room, signs out and student B signs in on the same phone
- **THEN** B sees B's own setting, or the default, not A's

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
