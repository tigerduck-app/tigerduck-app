# Design

## Context

See proposal.md for why. What shapes the approach:

- An imported class table (decision record 0023) is a share code's content kept in
  `imported_class_tables.json`: a student ID, a nickname, a placement (`rotation`, `longPressMenu`,
  `other`) and per term the course numbers, whose names, times and rooms the app looks up at the
  school (`School/Courses/CourseDetails.swift`). It never reaches the backend, is left out of
  backups and is deleted on sign-out. `ShownPersonModel` and the widgets' snapshot writer draw it.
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
- Requests, invitations waiting for an answer, blocking, or finding students by ID.
- Serving anything to a student who is not signed in.

## Decisions

### D1. Showing the code is one student's consent, confirming it the other's

The student who shows a code has agreed. The student who scans it or opens its link first reads
who it is from (`GET /pen-pals/codes/{code}`), sees that name and student ID, and pairs by
confirming; the backend pairs as soon as a live code is redeemed. A code lives 10 minutes, pairs
once and dies when its student asks for another.

Lost: pairing the moment a link is opened. A link is opened to see what it is, and pairing turns
the opener's live class table on for a student they have not seen named yet.

Lost: a request the other student accepts. It needs an inbox, a pending state and a push, and it
lets a stranger send requests, which is the social feature the owner does not want.

Lost: a code that never expires, as a share code. A screenshot passed on would pair strangers
months later.

Lost: the student ID in the code, as in a share code. The link would name its student to whoever
sees it.

### D2. The link

`HTTPS://SHARE.TIGERDUCK.APP/PENPAL/<code>`, on the share host of decision record 0023 with a
type of its own. The code is 26 characters of Crockford base32 in upper case (130 random bits), so
the whole link is in the QR alphanumeric set. The backend stores only a hash of it.

Lost: a shorter code. Redeeming is limited to 10 tries a minute per student, but a short code
would rest on that limit alone.

### D3. One row per pairing, three switches a side

`pen_pal_pairings`: an ID of its own (a UUID, the `{id}` of the routes), the two students in a
fixed order with a unique constraint, the pairing time and three booleans for each student.
`pen_pal_codes`: the code's hash, its student, when it expires and when it was used.

Lost: one row per direction. Ending and counting would then touch two rows that must agree.

Lost: the student's backend ID in the routes. The pairing's ID tells nothing outside the pairing
and stops working when it ends.

### D4. Routes

All on `/v4`, behind `require_user`.

| Route | Does |
|---|---|
| `POST /pen-pals/codes` | issues a code: `{code, link, expires_at}` |
| `GET /pen-pals/codes/{code}` | who asked for it and when it expires; for its asker also whether it was used and the pairing it made |
| `POST /pen-pals` with `{code}` | pairs; returns the pen pal |
| `GET /pen-pals` | the list, with an ETag |
| `PATCH /pen-pals/{id}` with `{allow: {...}}` | changes the caller's own switches |
| `DELETE /pen-pals/{id}` | ends the pairing |
| `GET /pen-pals/{id}/class-table` | terms, course numbers, colours, clubs when allowed |
| `GET /pen-pals/{id}/assignments` | the assignments |

A pen pal in the list:

```json
{"id": "…", "student_id": "B11234567", "name": "王小明", "paired_at": "…Z",
 "allows_me": {"live_class_table": true, "clubs": false, "assignments": true},
 "i_allow": {"live_class_table": true, "clubs": false, "assignments": false},
 "paused": false,
 "versions": {"class_table": "9f2c…", "assignments": "41ab…"}}
```

Lost: one route returning everything of a pen pal. Assignments change often and carry text; the
class table changes a few times a term.

Redeeming and ending are safe to send twice: a second redeem of a code by the student who used it
returns the same pen pal, and a second `DELETE` of an ended pairing answers as the first did. A
pair that exists already is returned and the code is used, before the limit of 50 is looked at.
Reading and redeeming codes share one limit of 10 a minute per student; the asker's own reads of
their code are outside it.

Every read of a pen pal's data checks the pairing and its switches and takes the data in one
transaction's view, so an ending or a switch turned off cannot fall between the check and the data.

### D5. Versions in the list instead of polling each pen pal

`versions.class_table` hashes what the class table route would return to this caller, and
`versions.assignments` likewise; a route the caller may not read has a constant version. The app
reads the list with its ETag and then every route whose version differs from the one it last
applied, kept per pen pal, so a read that failed is tried again even when the list itself answers
304. The pairing screen polls its code's route every 2 seconds while the code shows, since a code
used by a student who is already a pen pal changes nothing in the list.

Lost: an ETag per pen pal route alone. Fifty pen pals would cost a hundred conditional requests on
every return to the app.

Lost: a push when something changes. It needs the notification permission and a new push kind for
a change nobody waits on.

### D6. The class table is course numbers and colours

The route returns `{terms: [{semester, courses: [{course_no, color}]}], clubs: [{id, color}]}`,
from the owner's courses that are enrolled or added by hand, have a course number and are not
hidden. The app feeds the terms to the lookup an imported class table uses.

Lost: sending names, times and rooms from `user_courses`. They are what the owner's app uploaded,
so a changed app could put any text on a pen pal's screen; course numbers can only resolve to what
the school says. It would also be a second way to draw the same table.

### D7. Assignments

`{assignments: [{id, semester, course_no, title, due_at, cutoff_at, description, done}]}`.
`due_at` is the student's own due time when the teacher gave them an extension. `description` is
`intro_html` reduced to text with the HTML parser the backend already uses (`selectolax`), images
and links dropped. `done` is true when Moodle has a submission or the student marked it done. The
grade, grading status, note, Moodle link and raw payload are not in the response model at all, so
no later field can leak them.

An assignment row can be written by the owner's app before the backend's own Moodle read has it:
the upload keeps a placeholder (`moodle_course_id` 0) with a title the app sent, and the first
upload of an account stores the app's title and description. Only rows the backend's read has
written are served, with the text of that read, so nothing an app sent reaches a pen pal as text.
The pull request adds whatever the rows need to tell the two apart.

The route answers an empty list unless one of the owner's devices syncs assignments, read from the
devices' switches: the backend keeps assignment rows for reminders after assignment sync is turned
off.

Lost: sending `intro_html` for the app to sanitise. Each app would then need its own rule for what
an attachment is.

### D8. Paused and frozen are answers, not stored states

A pairing is paused when either student has no device with TigerSync on; the list says so and the
two data routes answer 409 `paused`. With `live_class_table` off the class table route answers 403
`class_table_frozen`. The app keeps the class table it last read in both cases and shows which it
is; clubs and assignments it keeps only while the list says they are allowed.

The app turns TigerSync off through a preference request whose failure it only logs today
(`Backend/Sync/CloudSyncLifecycle.swift`), so the backend could go on serving a student who thinks
they stopped. While the student has pen pals the switch therefore waits for the backend's answer
and stays on without it.

Lost: a snapshot kept on the backend for a frozen class table. The owner turned the switch off to
stop serving; a new device of the pen pal then shows the pen pal without a class table.

### D9. Ending deletes

`DELETE` removes the pairing row and, in the same transaction, the pairing's entry and its place
in `order` from both students' `pen_pals` documents, with a new revision for each. A `PUT` of that
document drops entries whose pairing is not the writer's, so a device that was offline cannot put
them back. This is the second settings document the backend reads into, after `notification`. An
operator's ending does the same and writes the audit log (`server/admin_audit.py`), which is the
one record that stays; a student's ending writes nothing.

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

`order` lists pen pals only. On a device that also has imported class tables the full order is
kept in the file; writing the document takes the pen pals out of it in order, and reading it
reorders the pen pals among themselves and leaves each imported class table where it was.

Lost: imported class tables in the document. Their course lists are other students', who shared a
code and did not agree to the backend holding it (the owner's decision, 2026-12-09).

Lost: nicknames on the pairing row. A nickname is the viewer's text about the other student and
must not reach them or an operator. The portal's inspection of a student's sync data returns every
settings document today (`portal/app/routes/moodle/inspection.py`); it returns `pen_pals` without
its contents.

### D11. One store, the existing screens

A pen pal is drawn by `ShownPersonModel`, the switcher, the gestures and the widgets' snapshot as
an imported class table is. New on the device are the API client, the list refresh, the pairing
screens, the switches screen, the nickname button, the colours and the assignment section, which
reuses the course sheet's own assignment rows and the grid's mark.

`ShownPersonModel` keeps drawing a person from memory after the store lost them, and the widgets
hold a snapshot of their own. Removing a pen pal therefore also switches a class table screen
showing them back to the student's own and writes the widgets and the Watch again.

Lost: a pen pal store of its own beside the imported one. Order, sections, switching and widgets
would each be written twice.

### D12. The share page and the link

`share.tigerduck.app/PENPAL/…` opens the app through the associated domain as `CLASSTABLE` does;
without the app the share page says what the link is and where to get the app, and shows nothing
of the code. An app that does not know `PENPAL` treats it as a newer app's type, as 0023 says.

## Risks / Trade-offs

- [A code is photographed and used by someone else within 10 minutes] → the showing student sees
  at once who paired, with name and student ID, and can end it; the default lets a new pen pal see
  the class table only.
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
