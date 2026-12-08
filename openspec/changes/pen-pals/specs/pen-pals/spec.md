# Spec Delta

## Purpose

How two students become pen pals, what each lets the other see, what the backend serves of a pen
pal, and how the apps list, show and refresh a pen pal's shared class table beside imported ones.

## ADDED Requirements

### Requirement: A pairing code is one-time and short-lived

A signed-in student SHALL be able to ask the backend for a pairing code. A code SHALL be valid for
10 minutes, SHALL pair once, SHALL carry no student ID, and SHALL stop working when the same
student asks for another.

#### Scenario: A code is issued
- **WHEN** a student asks for a pairing code
- **THEN** the backend returns a code, a link of the form `HTTPS://SHARE.TIGERDUCK.APP/PENPAL/<code>`
  and the time it expires, 10 minutes later

#### Scenario: A second code
- **WHEN** the student asks again before the first code was used
- **THEN** the first code no longer pairs

### Requirement: A code can be looked at without using it

A signed-in student holding a live code SHALL be able to read who asked for it, by school name and
student ID, and when it expires, without pairing. The student who asked for a code SHALL be able to
read whether it was used and, once it was, which pairing it made.

#### Scenario: Before confirming
- **WHEN** student B reads the code student A is showing
- **THEN** B gets A's name and student ID, nobody is paired and the code stays live

#### Scenario: The asker watches it
- **WHEN** A reads the code after B redeemed it
- **THEN** A gets that it was used and the pairing with B

### Requirement: Redeeming a code pairs both students at once

A signed-in student who sends a live code SHALL become a pen pal of the student who asked for it,
and that student of them, in the same step. The response SHALL carry the other student's school
name and student ID.

#### Scenario: Pairing
- **WHEN** student B sends the code student A is showing
- **THEN** A is in B's pen pals and B in A's, each with the other's name and student ID

#### Scenario: A used, expired or unknown code
- **WHEN** a student sends a code that was already used, is older than 10 minutes or never existed
- **THEN** the response is 404 `code_not_found` in all three cases and nobody is paired

#### Scenario: One's own code
- **WHEN** a student sends the code they asked for themselves
- **THEN** the response is 409 `own_code` and the code stays live

#### Scenario: Already pen pals
- **WHEN** B sends a code of A, who is already B's pen pal
- **THEN** the response is the existing pen pal, its switches unchanged, no second pairing, and the
  code is used, whatever the number of pen pals either has

#### Scenario: Sent twice
- **WHEN** B's redeeming request is retried after its answer was lost
- **THEN** the second answer is the pen pal the first one made

#### Scenario: Guessing codes
- **WHEN** one student reads or sends more than 10 codes within a minute
- **THEN** further attempts get 429 until the minute is over

### Requirement: Pairing needs TigerSync on both sides and room for one more

Asking for a code and redeeming one SHALL be refused with 409 `sync_off` while the caller's
TigerSync is off, and redeeming SHALL be refused with 409 `pen_pal_unavailable` while the other
student's is. A student SHALL have at most 50 pen pals: asking for a code at 50 SHALL get 409
`pen_pal_limit`, and so SHALL redeeming a new pairing when either student is at 50.

#### Scenario: TigerSync off
- **WHEN** a student whose TigerSync is off asks for a pairing code
- **THEN** the response is 409 `sync_off`

#### Scenario: The fifty-first
- **WHEN** a student with 50 pen pals redeems a code
- **THEN** the response is 409 `pen_pal_limit` and the code stays live

### Requirement: Each student sets what a pen pal may see of them

Each pairing SHALL hold, for each of its two students, three switches about that student's own
data: `live_class_table`, on at pairing, and `clubs` and `assignments`, off at pairing. A student
SHALL be able to change only their own three, and SHALL see both their own and the pen pal's.

#### Scenario: Defaults
- **WHEN** two students pair
- **THEN** each lets the other see their live class table and neither clubs nor assignments

#### Scenario: Turning one on
- **WHEN** A turns `assignments` on for pen pal B
- **THEN** B can read A's assignments and A's reading of B's is unchanged

#### Scenario: Not one's own
- **WHEN** A sends a change to what B lets A see
- **THEN** it is refused and B's switches are unchanged

### Requirement: Only a pen pal reads a student's shared data

The class table, clubs and assignments of a student SHALL be served only to a caller who is that
student's pen pal at the moment of the request. Any other caller, and any ID that is not one of the
caller's pairings, SHALL get 404. A response SHALL be built from one view of the pairing, its
switches and the data, so it never holds data from after the pairing ended or a switch was turned
off.

#### Scenario: Ended while a request is being answered
- **WHEN** A ends the pairing while B's request for A's class table is being answered
- **THEN** B gets either the class table as it was before the ending or 404, never one read after
  it

#### Scenario: A stranger with a pairing's ID
- **WHEN** student C, who is not A's pen pal, asks for the class table under the ID of the pairing
  of A and B
- **THEN** the response is 404

### Requirement: A shared class table is the owner's, as they see it, in course numbers

For a pen pal allowed the live class table, the backend SHALL serve every term the owner has
courses in, each as the course numbers on the owner's class table with the owner's colour for each.
It SHALL leave out courses the owner hid and courses without a course number, and SHALL send no
course name, custom or official, no time and no room.

#### Scenario: A dropped course
- **WHEN** the owner drops CS3001301 and their app uploads the new roster
- **THEN** the pen pal's next read of the class table has no CS3001301

#### Scenario: A hidden course and a custom name
- **WHEN** the owner hid EE2002701 and renamed MA1001302 to 微積分救我
- **THEN** the response has no EE2002701, and lists MA1001302 by its number with no name

#### Scenario: A course added by hand
- **WHEN** the owner added a course by hand
- **THEN** it is listed when it has a course number and left out when it has none

### Requirement: With the live class table off the backend serves no class table

While a student's `live_class_table` is off for a pen pal, that pen pal's request for the class
table SHALL get 403 `class_table_frozen`. The backend SHALL keep no earlier copy to serve.

#### Scenario: Frozen
- **WHEN** A turns `live_class_table` off for B and then drops a course
- **THEN** B's request gets 403 `class_table_frozen`, and B's device still holds the class table
  it last read

### Requirement: Subscribed clubs come with the class table when allowed

While a student's `clubs` is on for a pen pal, the class table response SHALL also list the clubs
the student subscribes to, each by its ID with the student's colour. While it is off the response
SHALL carry no club.

#### Scenario: Clubs off
- **WHEN** A's `clubs` is off for B
- **THEN** B's read of A's class table names no club

### Requirement: A pen pal's assignments carry what the teacher set and whether it is done

While a student's `assignments` is on for a pen pal, the backend SHALL serve that student's
assignments of courses on their shared class table: the course number, title, due and cut-off
times, the description as plain text, and whether it is done, by submission or by the student's own
mark. Title, times and description SHALL be the ones the backend itself read from Moodle. It SHALL
send no attachment, grade, grading status, note of the student's or Moodle link.

#### Scenario: What is sent
- **WHEN** A has an assignment with a description holding an image and a file link, a grade and a
  note A wrote
- **THEN** B reads its title, times, the description's text and its done state, and none of the
  image, link, grade or note

#### Scenario: An assignment only the owner's app reported
- **WHEN** A's app uploaded an assignment the backend's own Moodle read has not seen yet
- **THEN** B does not read it until the backend has, and then with the backend's title and
  description

#### Scenario: Assignment sync off
- **WHEN** A's `assignments` is on for B but none of A's devices syncs assignments, while the
  backend still holds A's assignments for reminders
- **THEN** B reads an empty list

### Requirement: A pen pal reads no assignment the owner left out or did not allow

The backend SHALL serve a pen pal no assignment of a course whose assignments the owner ignores,
and SHALL answer 403 `not_allowed` while the owner's `assignments` is off for that pen pal.

#### Scenario: An ignored course
- **WHEN** A ignores the assignments of CS3001301
- **THEN** B reads no assignment of CS3001301

#### Scenario: Not allowed
- **WHEN** A's `assignments` is off for B and B asks for A's assignments
- **THEN** the response is 403 `not_allowed`

### Requirement: One list read tells what changed

The list of a student's pen pals SHALL carry, for each, a version of their class table and one of
their assignments as that caller may read them, and an ETag over the whole list. A version SHALL
change exactly when what that caller would read changes.

#### Scenario: Nothing changed
- **WHEN** a student sends the list's ETag and no pen pal, switch or version changed
- **THEN** the response is 304

#### Scenario: One pen pal dropped a course
- **WHEN** one of a student's pen pals drops a course
- **THEN** the next list read is 200, only that pen pal's class table version differs, and the
  other versions are the same as before

### Requirement: Either student ends the pairing for both

A student SHALL be able to end a pairing. From that moment neither SHALL read the other's data,
the pairing SHALL be gone from both lists, and the backend SHALL keep nothing of it: it SHALL also
take the pairing's nickname, section and place out of both students' `pen_pals` documents.

#### Scenario: Ending
- **WHEN** A ends the pairing with B
- **THEN** B's next list read has no A and B's requests for A's data get 404

#### Scenario: Ended twice
- **WHEN** the ending request is retried after its answer was lost
- **THEN** the second answer is also a success

#### Scenario: A document written by a device that was offline
- **WHEN** B's phone, offline during the ending, later writes a `pen_pals` document still naming
  the pairing
- **THEN** the backend stores it without that pairing's entries

#### Scenario: Pairing again
- **WHEN** A and B pair again later
- **THEN** it is a new pairing with the default switches and no nickname

### Requirement: TigerSync off pauses a pairing

While TigerSync is off on every device of a student, their pairings SHALL stay and SHALL be listed
as paused to both students, and neither student SHALL be served the other's class table or
assignments. When TigerSync is on again on one of them the pairings SHALL work as before, with
their switches.

#### Scenario: One of two devices
- **WHEN** A turns TigerSync off on the phone and leaves it on on the tablet
- **THEN** A's pairings are not paused

#### Scenario: Turned off and on
- **WHEN** A turns TigerSync off and on again a day later
- **THEN** in between B sees A as paused and reads none of A's data, and afterwards B reads A's
  class table without pairing again

### Requirement: Deleting an account ends its pairings

When a student's account is deleted from the backend, every pairing of theirs SHALL end as if they
had ended it.

#### Scenario: A deregistered student
- **WHEN** an operator deregisters student A
- **THEN** A is gone from every pen pal's list

### Requirement: An operator sees a student's pen pals and can end a pairing

The portal's student page SHALL list the student's pen pals by student ID and name, and SHALL let
an operator end one pairing after giving a reason, recorded in the audit log with the operator. It
SHALL show no switch and no nickname. Ending SHALL act as when a student ends it.

#### Scenario: Ended by an operator
- **WHEN** an operator ends the pairing of A and B with the reason "reported by B"
- **THEN** the pairing is gone for both and the audit log holds the operator, both students and
  the reason

### Requirement: Nickname, order and section are the student's own

The nickname a student gives a pen pal or themselves, the order of their class table list and each
pen pal's section SHALL sync between that student's own devices as the `pen_pals` settings document
and SHALL never be sent to a pen pal or shown to an operator: the portal's view of a student's
settings documents SHALL leave this document's contents out. An imported class table SHALL stay
on the device it was imported on.

#### Scenario: An operator inspects a student's synced data
- **WHEN** an operator opens the settings documents of a student who nicknamed a pen pal
- **THEN** the `pen_pals` document is listed without its contents

#### Scenario: A new phone
- **WHEN** a student signs in on a new phone
- **THEN** their pen pals are listed with the nicknames, order and sections of the old phone, and
  the imported class tables of the old phone are not there

### Requirement: The apps show a pairing code and pair from one

The iOS and iPadOS app SHALL show a pairing code as a QR code and as a link to send, and while a
code is on screen SHALL ask the backend every 2 seconds whether it was used. A user who scans such
a code or opens such a link SHALL first see who asked for it, by name and student ID, and SHALL be
paired only on confirming. On pairing, both students SHALL see the other's name and student ID and
a field for a nickname.

#### Scenario: Shown and scanned
- **WHEN** B scans the code on A's screen and confirms
- **THEN** within a few seconds both phones show the other's name and student ID, without a push

#### Scenario: A link opened out of curiosity
- **WHEN** B opens a pairing link and closes the confirmation without confirming
- **THEN** nobody is paired and A reads nothing of B

#### Scenario: A link opened signed out
- **WHEN** a pairing link is opened while nobody is signed in or before onboarding ends
- **THEN** the app keeps it until a student is signed in, as it does a class table share link, and
  then shows the confirmation if the code is still live

#### Scenario: The demo account or the Mac
- **WHEN** a pairing link is opened in the demo account or on the Mac
- **THEN** the app says pairing is not available there and pairs nobody

#### Scenario: A link opened without TigerSync
- **WHEN** a student whose TigerSync is off opens a pairing link
- **THEN** the app says TigerSync is needed and pairs nobody

### Requirement: The class table list holds pen pals and imported class tables together

The class table list SHALL order pen pals and imported class tables in one list across its
sections and SHALL mark an imported class table as one. Each row SHALL have a button that edits its
nickname, the student's own row included. A row without a nickname SHALL show the school's name, a
space and the student ID, or the student ID alone when no name is known, and the nickname field
SHALL show the same as its placeholder. Tapping a pen pal SHALL open that pen pal's switches.

#### Scenario: Clearing a nickname
- **WHEN** the user clears the nickname of pen pal 王小明 B11234567
- **THEN** the row shows 王小明 B11234567

#### Scenario: The student's own row
- **WHEN** the user gives their own row a nickname
- **THEN** it shows on this student's devices and nowhere else

### Requirement: A shared class table is shown like an imported one, with what its owner allows

The app SHALL show a shared class table through the screens of an imported class table, looking
its courses up at the school, with the owner's colours. It SHALL draw the owner's subscribed clubs
when allowed and, when allowed, SHALL list the owner's assignments in a course's sheet and mark a
course that has one not done as it marks the student's own. Nothing on it SHALL be editable.

#### Scenario: An assignment not done
- **WHEN** a pen pal who allows assignments has one not done in CS3001301
- **THEN** CS3001301 on their shared class table carries the mark and its sheet lists the
  assignment with its title, times and description

#### Scenario: Assignments not allowed
- **WHEN** the pen pal does not allow assignments
- **THEN** the course sheet shows no assignment section for them and no mark

### Requirement: The apps refresh pen pals with one conditional read

On launch, on return to the app and on pull to refresh, the app SHALL read the list with its ETag
and SHALL then read each class table and each assignment list whose version differs from the one
it last applied. An answer for a pairing no longer in the list, or asked for another account, SHALL
be discarded.

#### Scenario: A quiet day
- **WHEN** the app returns to the foreground and nothing changed
- **THEN** it makes one request, answered 304

#### Scenario: A read that failed
- **WHEN** the list was read but a changed class table's read timed out, and the next list read is
  304
- **THEN** the app reads that class table again, since it never applied the version the list holds

### Requirement: The apps say when a shared class table is not current

A shared class table the backend no longer serves SHALL stay on the device as last read, shown
with the date it was read when its owner turned the live class table off and as paused when its
owner's TigerSync is off. While the student's own TigerSync is off, the app SHALL list pen pals as
paused and SHALL show no shared class table. While the student has pen pals the app SHALL ask
before turning TigerSync off and SHALL turn it off only once the backend has confirmed it.

#### Scenario: Frozen
- **WHEN** a pen pal turned their live class table off last week
- **THEN** their class table shows as it was then, with that date

### Requirement: The apps drop what a pen pal stopped allowing

When a list read shows that a pen pal no longer allows clubs or assignments, the app SHALL delete
what it kept of them at once, whether or not the class table is frozen or paused.

#### Scenario: Clubs turned off after freezing
- **WHEN** a pen pal turns the live class table off and clubs off, and the student's app refreshes
- **THEN** the class table stays as last read and the pen pal's clubs are no longer drawn

#### Scenario: Turning TigerSync off
- **WHEN** a student with pen pals turns TigerSync off
- **THEN** the app asks first, and after it is off their pen pals are listed as paused

#### Scenario: Turning TigerSync off without a connection
- **WHEN** a student with pen pals turns TigerSync off while the backend cannot be reached
- **THEN** TigerSync stays on and the app says it could not be turned off

### Requirement: Pairing replaces an imported class table of the same student

When a student pairs with someone whose class table they imported, the app SHALL replace the
imported entry with the pen pal, keeping its nickname, place and section.

#### Scenario: From a copy to a pen pal
- **WHEN** a student who imported B11234567's class table as 阿明, second in the list, pairs with
  B11234567
- **THEN** the list has one row for them, still 阿明 and still second, now a pen pal

### Requirement: An ended pairing and a sign-out leave the device

When the list no longer holds a pen pal, the app SHALL delete what it kept of them at that
refresh and SHALL stop showing it everywhere: a class table screen showing it returns to the
student's own, and widgets and the Watch are written again without it. On sign-out it SHALL delete
every pen pal's data from the device, and after the next sign-in SHALL restore the pen pals from
the backend.

#### Scenario: Ended while it is on screen
- **WHEN** the refresh that finds the pairing ended runs while that shared class table is shown
- **THEN** the screen shows the student's own class table, and no widget keeps the pen pal's

#### Scenario: Ended while offline
- **WHEN** a pen pal ends the pairing while the student's phone is offline
- **THEN** the class table stays until the phone's next refresh online, and is deleted then

### Requirement: Share codes and imported class tables stay as they are

The app SHALL keep sharing and importing class tables by share code as before this change, with
TigerSync on or off. An imported class table SHALL not change by itself; importing a newer code of
the same student replaces it, as before.

#### Scenario: A share code with TigerSync off
- **WHEN** a student with TigerSync off scans a class table share code
- **THEN** the class table is imported as before

### Requirement: The Mac shows shared class tables and manages none

The macOS app SHALL show pen pals' shared class tables with the nicknames, order and sections the
student's other devices set, and SHALL offer no pairing, no ending and no switches.

#### Scenario: On the Mac
- **WHEN** a student who paired on their phone opens the Mac app
- **THEN** the pen pal's shared class table is there to switch to

### Requirement: The demo account has a made-up pen pal

The demo account SHALL show one made-up pen pal with all three switches on, from its fixture and
without the network, and SHALL show a pairing code that pairs nobody.

#### Scenario: App Review
- **WHEN** the demo account opens the class table list offline
- **THEN** it lists the made-up pen pal, whose shared class table shows clubs and assignments

### Requirement: Nothing a pen pal typed is shown

Every text the app shows about a pen pal SHALL come from the school, from the backend's record of
the school's data, or from the viewing student's own typing.

#### Scenario: A renamed course
- **WHEN** a pen pal renamed a course on their own class table
- **THEN** the viewing student sees the school's name for it
