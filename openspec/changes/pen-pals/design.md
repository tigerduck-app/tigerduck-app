# Design

## Context

See proposal.md for why. What shapes the approach:

- An imported class table (decision record 0023) is a share code's content kept in
  `imported_class_tables.json`: a student ID, a nickname, a placement (`rotation`, `longPressMenu`,
  `other`) and per term the course numbers, whose names, times and rooms the app looks up at the
  school (`School/Courses/CourseDetails.swift`). It never reaches the backend, apart from its
  current term's course numbers in the list `signed-in-feeds` asks course changes with, is left
  out of backups and is deleted on sign-out. `ShownPersonModel` and the widgets' snapshot writer draw it.
- The backend holds, while a student's TigerSync is on, their courses per term (`user_courses`,
  with `course_no`, `enrollment_status` and `source`), their hidden courses as tombstones, their
  colours and custom names (`user_course_overrides`) and, with assignment sync on, their
  assignments (`user_assignments`: title, times, `intro_html`, submission state and also the
  grade) with the student's own mark and note (`user_assignment_overrides`). Turning course sync
  off on every device deletes the courses. It holds a `display_name` per student, read from
  Moodle at sign-in, and nothing about one student's relation to another.
- A settings document is opaque JSON per student and namespace, compared and swapped by revision;
  `club_subscriptions` keeps a time beside each value and the apps merge by it (decision record
  0030).
- The owner's rule: a user sees only text from the school, from the backend's record of it, or
  that they typed themselves.

## Goals / Non-Goals

**Goals:**

- One interaction pairs two students both ways.
- A shared class table follows its owner's without either student doing anything.
- The owner of data decides, per pen pal, who reads it, and the backend enforces that.
- A day on which nothing changed costs one request answered 304.
- The existing screens and stores of an imported class table carry a shared one.

**Non-Goals:**

- Any text passing from one student to another.
- An inbox of requests, blocking, or finding students by ID.
- Serving anything to a student who is not signed in.

## Decisions

### D1. Both students agree, each seeing who the other is

The student who shows a code has not yet agreed to anyone. The student who scans it or opens its
link reads who it is from (`POST /pen-pals/codes/look`), sees that name and student ID and asks to
pair by confirming. The student showing the code then sees who asks and accepts or refuses. The
backend creates the pairing on the accept and not before. A code lives 10 minutes, takes one
request and dies when its student asks for another or takes it back, which the app does on leaving
the code's screen when it can reach the backend.

Lost: pairing the moment a code is redeemed. A link is opened to see what it is, and a code shown
on a screen can be photographed; either way a live class table would be turned on for a student
the other has not seen named.

Lost: a request the other student answers later, from a list. It needs an inbox, a pending state
that outlives the screen and a push, and it lets a stranger queue requests; here the request lives
only while the code's screen is open.

Lost: a code that never expires, as a share code. A screenshot passed on would reach its student
months later.

Lost: the student ID in the code, as in a share code. The link would name its student to whoever
sees it, without the backend being asked.

### D2. The link

`HTTPS://SHARE.TIGERDUCK.APP/PENPAL/<code>`, on the share host of decision record 0023 with a
type of its own. The code is 26 characters of Crockford base32 in upper case (130 random bits), so
the whole link is in the QR alphanumeric set. The backend stores only a hash of it.

Lost: a shorter code. Reading and asking with codes are limited to 10 a minute per student, but a
short code would rest on that limit alone.

### D3. One row per pairing, three switches a side

`pen_pal_pairings`: an ID of its own (a UUID, the `{id}` of the routes), the two students in a
fixed order with a unique constraint, the pairing time and three booleans for each student.
`pen_pal_codes`: an ID of its own, the code's hash, its owner, when it expires, its state
(`waiting`, `asked`, `paired`, `spent`), the requester, when the requester last read the outcome,
and the pairing it made.

Lost: one row per direction. Ending and counting would then touch two rows that must agree.

Lost: the student's backend ID in the routes. The pairing's ID tells nothing outside the pairing
and stops working when it ends.

### D4. Routes

All on `/v4`, behind `require_user`.

| Route | Does |
|---|---|
| `POST /pen-pals/codes` | issues a code: `{id, code, link, expires_at}` |
| `GET /pen-pals/codes/{id}` | for its owner: `waiting`, `asked` with who asks, `paired` with the pairing, or `gone` |
| `POST /pen-pals/codes/{id}/accept` | its owner accepts; creates the pairing and returns the pen pal |
| `DELETE /pen-pals/codes/{id}` | its owner takes it back or refuses |
| `POST /pen-pals/codes/look` with `{code}` | for a holder: who asked for it and when it expires; for the requester: `asked`, `paired` with the pen pal, or `refused` |
| `POST /pen-pals/codes/ask` with `{code}` | the holder asks to pair; answered `asked` |
| `POST /pen-pals/codes/withdraw` with `{code}` | the requester takes the request back |
| `GET /pen-pals` | the list, with an ETag |
| `PATCH /pen-pals/{id}` with `{allow: {...}}` | changes the caller's own switches |
| `DELETE /pen-pals/{id}` | ends the pairing |
| `GET /pen-pals/{id}/class-table` | terms, course numbers, colours |
| `GET /pen-pals/{id}/clubs` | club IDs and colours |
| `GET /pen-pals/{id}/assignments` | the assignments |

The code is a secret for 10 minutes, and the backend logs each request's address, so the code
travels only in a body; its owner uses the code's `id`, which opens nothing for anyone else. The
link on the share host does carry the code in its address, as it must to be a link; whoever reads
it there can learn the owner's name and student ID with a session of their own, and can ask, which
the owner sees by name and refuses.

The code's row is kept until its 10 minutes are over, with its state and who asked. The student
who asked reads `refused` for every ending that is not a pairing: a refusal, the code taken back
or replaced by a second one, or an accept that found the two already paired, one of them at 50 or
one's course sync off. Everyone else gets 404, as for a code that never existed. The owner reads `gone` for the same
endings, and the screen offers a new code. Once a code has paired, taking it back, withdrawing
and asking for another code change nothing of the pairing.

The 10 minutes bound asking and accepting. The code's row, with its state, the owner's name, the
requester and the pairing's ID, answers its two students for an hour, so a requester whose read
comes just after the 10 minutes still learns of `paired`, and a retry of a call is answered from the
row: the same answer while the request stands, the request's ending once it has ended. After the
hour it answers nobody, and the nightly purge deletes it a day after the code expired; a code
nobody asked with is deleted as soon as its owner asks for another.

An accept checks, in this order: the code exists and has not expired (404), its request is still
there (409 `request_gone`), the two are not pen pals already (409 `already_pen_pals`), the owner's
course sync (409 `sync_off`), the requester's (409 `pen_pal_unavailable`), and room for one more on
both sides (409 `pen_pal_limit`). An ask checks the same from the requester's side. `paused_by` in
the list is `me`, `them` or `both` when `paused` is true.

A request stands only while the requester keeps the waiting screen open; the owner need not be
watching, and a request the owner never answers ends with the code. It is shown to the code's
owner from the first
read of its outcome by the requester, so a request that reaches the backend after its own
withdrawal, and is therefore never read, is never shown. Each such read renews it; 10 seconds
after the ask or the last read it lapses, read or not, and that student's leaving the waiting
screen withdraws it. Accepting a request that is gone answers 409 `request_gone`. Without this, the
student showing the code could accept minutes after the other walked away, and pair them unseen.

On the code's own screen, closing it takes the code back; leaving the app to send the link does
not, and the screen asks again when the app returns.

A pen pal in the list:

```json
{"id": "…", "student_id": "B11234567", "name": "王小明", "paired_at": "…Z",
 "allows_me": {"live_class_table": true, "clubs": false, "assignments": true},
 "i_allow": {"live_class_table": true, "clubs": false, "assignments": false},
 "paused": false, "paused_by": null,
 "versions": {"class_table": "9f2c…", "clubs": "0", "assignments": "41ab…"}}
```

Beside `pen_pals` the list answers `last_sharing_device`: whether the calling device is the only
one of the caller's with TigerSync and course sync both on, as the backend holds them, an
operator's override included. Only there does turning one off pause the pairings, so only there
does the app ask first. Two devices that read `false` at the same moment and both turn a switch
off pause the pairings unasked; the preferences route does not check what an app read.

`PATCH` changes the switches its body names and no other; an app sends the one the student
toggled, so a device showing an older state of another switch cannot put it back.

Lost: one route returning everything of a pen pal. Assignments change often and carry text; the
class table changes a few times a term; and clubs must be readable while the class table is
frozen.

Asking, accepting and ending are safe to send twice: the second answer is the first one's. A code
row is locked while it is asked with or accepted, so two students asking at once cannot both be
the one asked about, and the limit of 50 is checked under locks on both students, taken in the
order of their IDs so two crossed requests cannot wait on each other. Looking
at and asking with codes share one limit of 10 a minute per student, through the limiter the
sign-in routes use; a student's reads of their own code and of their own request, which the two
pairing screens repeat every 2 seconds, are outside it.

Every read of a pen pal's data checks the pairing and its switches and takes the data in one
transaction's view, so an ending or a switch turned off cannot fall between the check and the data.

### D5. Versions in the list instead of polling each pen pal

Each of the three versions hashes what its route would return to this caller; a route the caller
may not read has a constant version. The three routes carry ETags of their own too, compared only
after the pairing, the pause and the switch were checked, so an old ETag never turns a refusal
into a 304. The app
reads the list with its ETag and then every route whose version differs from the one it last
applied, kept per pen pal, so a read that failed is tried again even when the list itself answers
304. An answer is applied only if the newest list still holds that pen pal and still shows them
allowing it, so an answer that comes back late cannot restore what a newer list removed. What the app
deletes goes with its applied version, so clubs turned off and on again unchanged are read again. Each read names the version it answers with and the app
records that one, not the list's, so a change between the list and the read cannot be filed under
the older version. Both pairing screens poll the code every 2 seconds while they
show; that reads one row and no pen pal's data.

Lost: an ETag per pen pal route alone. Fifty pen pals would cost a hundred conditional requests on
every return to the app.

Lost: a push when something changes. It needs the notification permission and a new push kind for
a change nobody waits on.

### D6. The class table is course numbers and colours

The route returns `{terms: [{semester, courses: [{course_no, color}]}]}`, from the owner's courses
that are enrolled or added by hand, have a course number and have no tombstone: hiding deletes the
row and writes a tombstone, but a device that was offline can upload the row again beside it
(`server/sync/upload.py`), so the tombstone is checked, by the course's key and by its term and
number, since a first upload stores a row under any key. A removed hand-add stored again as one is
left out the same way; the school's row beside a removal shows, as on the owner's own devices. The clubs route returns `{clubs: [{id, color}]}` from the owner's
`club_subscriptions` document, the clubs it marks subscribed. The app feeds the terms to the lookup an imported class table uses.

A course number added by hand is free text of up to 64 characters on the backend, a term 16, a
colour 16, and the clubs come from an app-written document, so the routes pass only terms the
academic calendar lists, course numbers of at most 12 upper-case letters and digits, colours of the form
`#RRGGBB` and whole-number club IDs. A club or a colour of that document counts only with the time
it was set beside it, as the apps read it. Nothing else of what
an owner's app stored can reach a pen pal's screen or the school's course lookup.

Lost: sending names, times and rooms from `user_courses`. They are what the owner's app uploaded,
so a changed app could put any text on a pen pal's screen; course numbers can only resolve to what
the school says. It would also be a second way to draw the same table.

### D7. Assignments

`{assignments: [{id, semester, course_no, title, due_at, cutoff_at, description, done}]}`.
`due_at` and `cutoff_at` are the assignment's own, as the backend read them; a student's extension
is not served, since it can come from what the app uploaded. `description` is
`intro_html` reduced to text with the HTML parser the backend already uses (`selectolax`), images
and links dropped. `done` is true when Moodle has a submission or the student marked it done. The
grade, grading status, note, Moodle link and raw payload are not in the response model at all, so
no later field can leak them.

An assignment row can be written by the owner's app before the backend's own Moodle read has it:
the upload keeps a placeholder (`moodle_course_id` 0) with a title the app sent, and the first
upload of an account stores the app's title and description. Only rows the backend's read has
written are served, with the text of that read, so nothing an app sent reaches a pen pal as text.
A row does not say today who wrote its text, so a column records the backend's last read of it;
the migration leaves existing rows unmarked, and they are served after the backend's next read.
The stored `due_at` and `cutoff_at` hold the student's extension, so that read also stores the
two times Moodle listed in columns of their own, and those are the ones served.
The response's `id` is Moodle's assignment ID, not the row's.

The route answers an empty list unless one of the owner's devices syncs assignments, read from the
devices' switches: the backend keeps assignment rows for reminders after assignment sync is turned
off.

Assignments name their courses, and the route filters by the owner's current class table. Served
while the class table is frozen, it would tell a pen pal of courses added since, and tell a new
device of courses it never read. So it answers 403 `class_table_frozen` while `live_class_table`
is off, whatever `assignments` says; clubs name no course and stay their own.

Lost: sending `intro_html` for the app to sanitise. Each app would then need its own rule for what
an attachment is.

### D8. Paused and frozen are answers, not stored states

A pairing is paused when either student's course sync is off, which is when none of that
student's devices that are not deleted has both `cloud_sync_enabled` and `sync_courses` on, or
when either account is not active. A phone a student stopped using without signing out keeps
counting, as it does for every other sync rule. Paused is answered before frozen. It is read from the devices' switches, not from which rows exist: the iPhone app
uploads the roster for reminders with course sync off (`SyncPolicy.uploadsCourses`), and the
backend deletes courses when a device's switches change (`_cleanup_orphaned_sync_data`) or an
operator deletes a student's synced data, so rows can be there while the student shares nothing,
and missing while they do. It is a fact about the student, not about one device. The list says so and
the three data routes answer 409 `paused`, never rows kept for another purpose and never an empty
class table that would replace the copy a pen pal holds. With `live_class_table` off the class table route answers 403
`class_table_frozen`. The app keeps the class table it last read in both cases and shows which it
is; clubs it keeps only while it could read them now (allowed, not paused), and assignments only
while allowed, not paused and not frozen.

The app turns TigerSync and course sync off through preference requests whose failure it only
logs today (`PushRegistrationService.updateCloudSyncEnabled`, `updateSyncPreferences`), so the
backend could go on serving a student who thinks they stopped. While the student has pen pals
either switch therefore waits for the backend's answer and stays on without it.

Paused is the student's state, on the backend. A device shows pen pals only while its own
TigerSync is on, since it reads nothing from the backend otherwise; the list tells it which side
of each pairing is the cause when the backend says paused.

Lost: a snapshot kept on the backend for a frozen class table. The owner turned the switch off to
stop serving; a new device of the pen pal then shows the pen pal without a class table.

### D9. Ending deletes

Ending removes the pairing row and, in the same transaction, the pairing's entry and its place
in `order` from both students' `pen_pals` documents, with a new revision and a change log line
for each. A delete trigger on the row does it, so every way a pairing ends is the same one: a
student's `DELETE`, an operator's ending and the deletion of an account, where the foreign key
removes the row and the surviving student's document is cleaned. The portal deletes an account
with SQL of its own (`portal/app/routes/deregister.py`) and the backend replays deletions after
a restore (`server/auth/deletions.py`); neither needs code of its own for pen pals.
Every write of the document, the `PUT` and the first upload of an account
(`server/sync/upload.py`) alike, drops entries whose pairing is not the writer's, so a device that
was offline cannot put them back. The apps never remove an entry themselves, since a device with an older list would
then delete what another device just wrote for a new pen pal. This is the second settings document
the backend reads into, after `notification`. An
operator's ending does the same and writes the audit log (`server/admin_audit.py`). Every ending
also leaves one line, the pairing's ID and the time, in the log a restore from a backup replays,
as account deletions do; without it a restore would bring back a pairing its students ended. The
line names no student: a replay by the two students and the time would end a pairing they made
again later, and the line would keep for good who a deleted account was paired with. The trigger
queues the ending in the database and the portal, which alone can write the log, copies the queue
into it every five minutes; the host's backup stores the log off the machine. That line and the
audit row are the records that stay. A restore also turns every switch of every
pairing off, since a switch turned off after the backup would otherwise be on again, and logging
every switch change to replay it is more record than the feature should keep.

Ending a pairing and writing a `pen_pals` document for either of its students take that student's
sync lock (`lock_sync_state`), so a first write of the document cannot slip between the ending's
check and its cleaning.

Lost: keeping ended pairings. The student who ends one is taking their data back.

Lost: a block list. Pairing again takes a new code from one student and a scan by the other, which
is both agreeing again.

### D10. The list on the device, and what syncs

The store behind the class table list holds two kinds of entry, an imported class table as today
and a pen pal (the pairing's ID, student ID, name, what each allows, the terms last read and when).
Its file keeps its rules: left out of backups, deleted on sign-out.

The `pen_pals` settings document, merged by the time beside each value as `club_subscriptions` is:

```json
{"pen_pals": {"<pairing id>": {"nickname": "阿明", "nickname_at": "…Z",
                               "section": "rotation", "section_at": "…Z"}},
 "order": {"ids": ["<pairing id>", "…"], "at": "…Z"},
 "own": {"nickname": "", "nickname_at": "…Z"}}
```

The times in it are the device's, as in `club_subscriptions` (decision record 0030); the rule that
no device time reaches the backend is about edits the backend stamps, and this document it only
stores.

`order` lists pen pals only. On a device that also has imported class tables the full order is
kept in the file; writing the document takes the pen pals out of it in order, and reading it
reorders the pen pals among themselves and leaves each imported class table where it was.

A pen pal's entry in the file holds the versions the list last named beside the ones applied,
so a read that failed is tried again after a 304, and the clubs and the owner's colours last
read. Their assignments stay in memory and are read again after a launch: they carry another
student's descriptions, which would otherwise be rewritten with the file on every rename.

Lost: imported class tables in the document. Their course lists are other students', who shared a
code and did not agree to the backend holding it (the owner's decision, 2026-12-09).

Lost: nicknames on the pairing row. A nickname is the viewer's text about the other student and
must not reach them or be shown to an operator. The portal's inspection of a student's sync data
returns every settings document today (`portal/app/routes/moodle/inspection.py`); it returns
`pen_pals` without its contents. The document is stored as every settings document is, so someone
with the database can read it; the promise is about what the apps and the portal show.

### D11. One store, the existing screens

A pen pal is drawn by `ShownPersonModel`, the switcher, the gestures and the widgets' snapshot as
an imported class table is. New on the device are the API client, the list refresh, the pairing
screens, the switches screen, the colours and the assignment section, which
reuses the course sheet's own assignment rows and the grid's mark.

Those rows list assignments that are not done, by title and due time, and open Moodle on a tap;
the view model returns none of them while another person's class table is shown
(`ClassTableViewModel.hasAssignment`, `assignmentsFor`). For a pen pal the same rows and mark are
fed from the pen pal's assignments, and a tap opens the description, the one new view, because the
viewer is not in the course on Moodle.

The class table's share action opens the pairing code, whose screen carries the scanner. The
share code's screen moves to the class table's settings as exporting the class table, and the
menu's import item goes (the owner's decision, 2026-12-09): sharing then means the class table
that stays current, and the menu is one item shorter instead of one longer. The scanner reads both
kinds, so a student handed an old share code imports it from the same place, and the switcher
on the class table page keeps its own way into the scanner. On the tab bar a long press of the
Home tab opens the scanner, the class table tab's menu starts with sharing the class table, and
the More tab's opens Settings. The Mac, which pairs nobody, keeps its share code and its
import where they are.

Under the QR code stands the school's name and the student ID, so a screenshot says whose code it
is. The QR code carries the app's current icon in a circle at its centre and is made at error
correction level H for it; `LibraryQRRenderer` makes the library's at M. The two confirmations and
the nickname step are alerts over the screen they interrupt, which a sheet would cover. A pairing
code read in the scanner closes the scanner first, so its alerts stand over the class table, and
the wait for the other student's answer says so in its title.

Lost: a pen pal item of its own in the menu beside sharing and importing. Three items for one
idea, in a menu the owner finds too long already.

After a sign-out the next sign-in starts with TigerSync off on that device, so its pen pals come
back when the student turns it on there, while the pairings themselves never stopped if another
device kept syncing.

`ShownPersonModel` keeps drawing a person from memory after the store lost them, and the widgets
hold a snapshot of their own. Removing a pen pal therefore also switches a class table screen
showing them back to the student's own and writes the widgets again; the Watch's payload
holds only the student's own class table.

Lost: a pen pal store of its own beside the imported one. Order, sections, switching and widgets
would each be written twice.

### D12. The share page and the link

`share.tigerduck.app/PENPAL/…` opens the app through the associated domain as `CLASSTABLE` does;
without the app the share page says who the invitation is from and where to get the app. It asks
the backend with the code (`POST /v4/pen-pals/codes/inviter`, the one pen pal route without a
session) and shows the inviter's name and student ID, which whoever holds a live link may read;
the route changes nothing, answers only a code that still waits, and allows that page's origin
alone. A code the backend no longer knows shows that the invitation has expired. The page shows
the link as a QR code only on a wide landscape screen, for a phone to scan. An app that does not
know `PENPAL` treats it as a newer app's type, as 0023 says.

## Risks / Trade-offs

- [A code is photographed and used by someone else within 10 minutes] → the showing student is
  asked about that student by name and student ID and refuses.
- [The student showing the code must have its screen open to accept] → intended: nobody is
  paired by a request they did not see; and the request itself lasts only while the requester
  keeps the waiting screen open.
- [A student is pressed to pair] → either student ends it alone, and an operator can.
- [A phone that stays offline keeps a class table after the pairing ended] → accepted by the
  owner; the backend refuses it as soon as the phone is online.
- [The name is the school's] → pairing shows each student the other's real name; that is the
  point of confirming who paired.
- [Versions cost a query per pen pal on a list read] → at most 50, each an aggregate over indexed
  rows of one student; measured in the backend pull request.
- [Android has no pen pals for a while] → an iOS student and an Android student use a share code
  meanwhile; a pairing link opened on Android shows the share page.

## Migration Plan

Backend first: the tables and routes are new, so deploying changes nothing for released apps.
Then the share page, then iOS. Rollback of the backend is the reverse migration, which drops both
tables and the settings namespace. Imported class tables are untouched in every step.
