# 0034. Pen pals live on the backend, beside share codes

Status: accepted, its pairing replaced by [0035](0035-pen-pal-links-and-requests.md).
[0023](0023-class-table-share-code.md) stays in force.

## Context

A class table imported from a share code (0023) is a copy from the day it was shared: it does not
follow a dropped course, and two students must each scan the other. Students also want to see a
close classmate's clubs and assignments. The backend holds a student's courses, colours and
assignments while their TigerSync is on. The owner wants no social features, and a user must see
only text from the school, from the backend's record of it, or of their own typing.

## Decision

- Two students become pen pals through a one-time code the backend issued to one of them, valid
  10 minutes, on the share host as `PENPAL/<code>`. The other scans or opens it; each is shown
  the other's name and student ID and confirms, and only then are they paired, mutually. Both
  need TigerSync on.
- Each student sets, per pen pal, what that pen pal reads of them: the live class table, clubs,
  assignments. The backend enforces it on every read.
- The backend serves a shared class table as course numbers and colours. The app looks the
  courses up at the school, as for an imported class table.
- Nickname, order and section of a student's pen pals sync as that student's own settings
  document. They never reach the pen pal or an operator.
- Share codes stay, unchanged: one-way, offline, without TigerSync, readable from other apps. An
  imported class table never updates by itself and stays on the device, except that its current
  term's course numbers, without its student, are in the list the app asks course changes with
  ([0033](0033-course-changes-and-bulletins-need-a-session.md)). Pairing with the same student
  replaces it.

## Alternatives

- Replace share codes with pen pals: sharing would need TigerSync on both sides, and codes from
  other apps and from the Android app before it has pen pals would stop working.
- Refresh an imported class table from the backend by its student ID: its owner never agreed to
  that when sharing a code, and anyone holding a code could follow them.
- Requests that wait in an inbox, or looking a student up by ID: a way for strangers to reach a
  student. A request here exists only while its requester keeps the waiting screen open, and is
  accepted only from the screen that shows the code.
- Serve course names, times and rooms from the owner's upload: a changed app could then put any
  text on a pen pal's screen.
- Keep a frozen copy on the backend when the live class table is turned off: the owner turned it
  off to stop the backend serving it.

## Consequences

- The class table list holds two kinds of entry, shared and imported, in one order.
- A pen pal's data is on a device only while that device is signed in, and a device that stays
  offline keeps it after the pairing ended until it is next online.
- Pairing shows each student the other's name as the school has it.
- An operator can list a student's pen pals and end a pairing.
- An ended pairing leaves one line on the backend, the pairing's ID and the time and neither
  student's ID, so that a restore from a backup ends it again; nothing else of it is kept.
- "TigerSync on" means its course sync too: a student who syncs no courses shares none.
