# Proposal

## Why

A class table added from a share code is a copy from the day it was shared: when its owner drops a
course mid-term, everyone who imported it keeps seeing the old one, and both students must scan
each other to exchange. Students also want to see a little more of a close classmate's term, their
clubs and assignments, without the app becoming a social network.

## What Changes

- **Pen pals.** Two students pair in one step: one shows a QR code or sends a link holding a
  one-time code from the backend, the other scans or opens it, each sees who the other is and
  confirms, and each becomes the other's pen pal. Both must be signed in, online and have TigerSync and its course sync on. At most 50 pen pals each.
- **What each lets the other see**, per pen pal, three switches set by the owner of the data: the
  live class table (on by default), subscribed clubs (off) and assignments (off).
- **Shared class tables stay current.** The backend serves a pen pal's class table for every term
  as its owner sees it: course numbers and colours, without hidden courses, courses with no course
  number or custom names. The app looks the courses up at the school as it does for an imported
  class table, so every word shown comes from the school.
- **Assignments** of a pen pal show in the course sheet of their shared class table: title, due
  and cut-off times, description as text and whether it is done, as the backend itself read them
  from Moodle. Never attachments, grades, notes or Moodle links.
- **The class table list** holds pen pals and imported class tables in one order. A pencil button
  on each row edits its nickname, the student's own row included; tapping a pen pal opens its
  switches. Nickname, order and section of pen pals sync as the `pen_pals` settings document and
  are never sent to the pen pal.
- **Share codes stay** as they are (decision record 0023): one-way, offline, readable from other
  apps. An imported class table never becomes a shared one; pairing with the same student replaces
  it and keeps its nickname and place.
- The portal lists a student's pen pals and can end a pairing with a reason, audited.

Out of scope:

- Grades (tigerduck-app#1098) and a pen pal screen of its own.
- Anything one student writes reaching another: no messages, no notes, no nicknames, no custom
  course names.
- Pairing and managing pen pals on the Mac, which shows shared class tables only.
- The Android app, which implements the same routes when its maintainer schedules it
  (`feat/friends`).
- A push when a pen pal's class table changes.

## Capabilities

### New Capabilities
- `pen-pals`: pairing two students, what each lets the other see, what the backend serves of a pen
  pal, and how the apps list, show and refresh shared class tables beside imported ones.

### Modified Capabilities

None. `feed-access` (the change `signed-in-feeds`) already has the app list a shared class
table's courses for course changes.

## Impact

- Backend (`tigerduck-backend`): new tables for pairings and pairing codes with a migration, a
  `pen-pals` router on `/v4`, the `pen_pals` settings namespace with its migration, an operator
  route and the portal's student page, account deletion, `docs/api-v4.md`, `server/AGENTS.md`.
- Apple apps: `swift/TigerDuck/Features/ClassTable/Sharing/`, `Stores/ImportedClassTableStore.swift`
  and `Persistence/ImportedClassTableFile.swift` (the list now holds both kinds),
  `Features/ClassTable/ShownPersonModel.swift`, the course sheet's assignment section, a new
  settings document beside `Backend/Sync/ClubSubscriptions*`, `Account/SignOutPlan.swift`,
  `Account/Demo/`, the Mac class table.
- Share page (`tigerduck-app/web-share`) and the app's associated domains: a `PENPAL` link type.
- Strings in `app-translation`, approved by the owner as files; the screens after an approved
  mock.
- Decision record 0034, beside 0023.
- Depends on `signed-in-feeds` for course changes on a shared class table.
