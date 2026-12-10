# Spec Delta

## Purpose

How two students become pen pals, what each lets the other see, what the backend serves of a pen
pal, and how the apps list, show and refresh a pen pal's shared class table beside imported ones.

## ADDED Requirements

### Requirement: A pairing code is one-time and short-lived

A signed-in student SHALL be able to ask the backend for a pairing code. A code SHALL be valid for
10 minutes, SHALL carry no student ID, SHALL serve one request to pair, and SHALL stop working when
its student asks for another or takes it back. A code SHALL reach the backend only in a request's
body, never in its address.

#### Scenario: A code is issued
- **WHEN** a student asks for a pairing code
- **THEN** the backend returns the code, a link of the form
  `HTTPS://SHARE.TIGERDUCK.APP/PENPAL/<code>`, the time it expires, 10 minutes later, and an ID
  that is not the code, by which that student reads and answers it

#### Scenario: A second code
- **WHEN** the student asks again before the first code was used
- **THEN** the first code no longer works

#### Scenario: Taken back
- **WHEN** the student takes their code back
- **THEN** it no longer works, and a request to pair that was waiting on it is refused

### Requirement: A code can be read without using it

A signed-in student holding a live code SHALL be able to read who its owner is, by school name and
student ID, and when it expires, without asking to pair. The code's owner SHALL
be able to read whether someone has asked to pair with it, who, and what became of it.

#### Scenario: Before asking
- **WHEN** student B reads the code student A is showing
- **THEN** B gets A's name and student ID, nobody is paired and the code stays live

### Requirement: Two students are paired only when both have agreed

A student holding a live code, the requester, SHALL be able to ask to pair with the student the
code was issued to, its owner. The owner SHALL then be told who asks, by name and student ID, and
the two SHALL become each other's pen pals only when the owner accepts. Refusing, taking the code
back or letting it expire SHALL pair nobody. Once someone has asked, the code SHALL take no second
request.

#### Scenario: Both agree
- **WHEN** B asks to pair with the code A is showing and A accepts
- **THEN** A is in B's pen pals and B in A's, each with the other's name and student ID

#### Scenario: The one who showed the code refuses
- **WHEN** B asks to pair and A refuses, or takes the code back
- **THEN** nobody is paired, B reads that it was refused, and to everyone else the code is unknown

#### Scenario: Nobody answers
- **WHEN** B asks to pair and A does nothing until the code expires
- **THEN** nobody is paired, and A has learned B's name and student ID and nothing else of B

### Requirement: A request to pair stands only while the requester is there

A requester SHALL be able to withdraw. A request SHALL be shown to the code's
owner only from the first time the requester reads its outcome, SHALL lapse 10 seconds after it
was made or last read, and accepting a request that was withdrawn, lapsed or never read SHALL pair
nobody and answer 409 `request_gone`.

#### Scenario: The requester walked away
- **WHEN** B confirms, then closes the app, and A accepts a minute later
- **THEN** A gets 409 `request_gone` and nobody is paired

#### Scenario: A request that arrives after its withdrawal
- **WHEN** B confirms and backs out at once, and the withdrawal reaches the backend before the
  request does
- **THEN** the late request is never read by B, so A is never shown it and cannot accept it

#### Scenario: Withdrawn
- **WHEN** B confirms and then backs out of the waiting screen
- **THEN** A's screen stops showing B's request, and the code no longer works

### Requirement: A code that took a request is spent, and both are told how it ended

A code SHALL be spent once its request ends without a pairing: refused, withdrawn, lapsed, the
code taken back or replaced by a second one, or an accept that found the two already paired, one
of them at 50 or one's course sync off. Until its 10 minutes are over the requester SHALL read
`refused` and the owner SHALL read `gone`; accepting it SHALL answer 409 `request_gone`, and asking
with it again SHALL answer `refused`.

#### Scenario: The owner's screen after a withdrawal
- **WHEN** B withdraws while A's screen shows B's request
- **THEN** A's next read is `gone`, and A's screen offers a new code

#### Scenario: Back after a lapse
- **WHEN** B's app was in the background for a minute after asking, and B returns
- **THEN** B reads `refused`

#### Scenario: Taken back after it paired
- **WHEN** A accepts and closes the code's screen, which takes the code back, before B has read
  the outcome
- **THEN** the pairing stands and B reads `paired`

#### Scenario: Withdrawn as it paired
- **WHEN** B leaves the waiting screen, which withdraws, at the moment A's accept went through
- **THEN** the pairing stands, and B learns of it from the list

#### Scenario: Course sync turned off while waiting
- **WHEN** B turns course sync off after asking, and A accepts
- **THEN** A gets 409 `pen_pal_unavailable`, B reads `refused` and nobody is paired

#### Scenario: Each asks with the other's code
- **WHEN** A and B each show a code on one device and ask with the other's on a second, and both
  owners accept
- **THEN** the first accept pairs them, the second gets 409 `already_pen_pals`, and there is one
  pairing

#### Scenario: Full at the last moment
- **WHEN** A reaches 50 pen pals on another device after B asked
- **THEN** A's accept gets 409 `pen_pal_limit` and B reads `refused`

#### Scenario: A spent, expired or unknown code
- **WHEN** a student other than the requester reads or asks with a code that already took a
  request, is older than 10 minutes or never existed
- **THEN** the response is 404 `code_not_found` in all three cases

#### Scenario: One's own code
- **WHEN** a student asks to pair with the code they asked for themselves
- **THEN** the response is 409 `own_code` and the code stays live

#### Scenario: Already pen pals
- **WHEN** B asks with a code of A, who is already B's pen pal
- **THEN** the response is 409 `already_pen_pals`, nothing changes and the code stays live

#### Scenario: Sent twice
- **WHEN** B's asking or A's accepting is retried after its answer was lost, while the request
  stands or after it paired
- **THEN** the second answer is the same as the first, and there is one pairing

#### Scenario: Accepted in the last second
- **WHEN** A accepts just before the code's 10 minutes are over and B's next read comes after them
- **THEN** B reads `paired`

#### Scenario: Two students ask at once
- **WHEN** B and C ask with the same code at the same moment
- **THEN** one of them is the one A is asked about and the other gets 404 `code_not_found`

#### Scenario: Guessing codes
- **WHEN** one student reads or asks with more than 10 codes within a minute
- **THEN** further attempts get 429 until the minute is over

#### Scenario: Waiting for the answer
- **WHEN** B, having asked, reads the outcome every 2 seconds for a minute
- **THEN** none of those reads is refused: a student's reads of their own request, and of their own
  code, are outside the limit

### Requirement: Pairing needs TigerSync on both sides and room for one more

A student's course sync is on while at least one of their devices has TigerSync and its course
sync both on. Asking for a code, asking to pair and accepting SHALL be refused with 409 `sync_off`
while the caller's course sync is off, and with 409 `pen_pal_unavailable` while the other
student's is. A
student SHALL have at most 50 pen pals: asking for a code at 50 SHALL get 409 `pen_pal_limit`, and
so SHALL asking to pair and accepting when either student is at 50.

#### Scenario: TigerSync off
- **WHEN** a student whose TigerSync is off asks for a pairing code
- **THEN** the response is 409 `sync_off`

#### Scenario: The fifty-first
- **WHEN** a student with 50 pen pals asks to pair
- **THEN** the response is 409 `pen_pal_limit` and the code stays live

### Requirement: Each student sets what a pen pal may see of them

Each pairing SHALL hold, for each of its two students, three switches about that student's own
data: `live_class_table`, on at pairing, and `clubs` and `assignments`, off at pairing. A student
SHALL be able to change only their own three, and SHALL see both their own and the pen pal's. A
change SHALL name the switches it changes and SHALL leave the others as the backend has them.

#### Scenario: Defaults
- **WHEN** two students pair
- **THEN** each lets the other see their live class table and neither clubs nor assignments

#### Scenario: Turning one on
- **WHEN** A turns `assignments` on for pen pal B
- **THEN** B can read A's assignments and A's reading of B's is unchanged

#### Scenario: Two devices, two switches
- **WHEN** A turns `assignments` off on the phone, and then turns `clubs` on from a tablet that
  still shows `assignments` on
- **THEN** `clubs` is on and `assignments` stays off

#### Scenario: Not one's own
- **WHEN** A's change names anything but A's own three switches
- **THEN** it is refused with 422 and B's switches are unchanged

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

#### Scenario: A hidden course an older device uploaded again
- **WHEN** the owner hid EE2002701 and a device that had been offline uploads it again, so the
  backend holds both the course and the record of hiding it
- **THEN** the pen pal's response does not hold EE2002701

### Requirement: Only well-formed values of an owner reach a pen pal

The backend SHALL serve a pen pal no term the academic calendar does not list, no course number
that is not upper-case letters and digits, no colour that is not `#RRGGBB` and no club ID that is
not a whole number.

#### Scenario: A course number that is a sentence
- **WHEN** a changed app stored a course by hand whose number is `HELLO THERE!`
- **THEN** the pen pal's response does not hold it

#### Scenario: A term that is not one
- **WHEN** a changed app stored a course under the term `hi there`
- **THEN** the pen pal's response holds neither that term nor its course

### Requirement: Each of a pen pal's three reads is conditional, after its checks

The class table, clubs and assignments responses SHALL each carry an ETag and SHALL be answered 304
to a request that sends it when nothing in them changed. The pairing, the switch and the pause
SHALL be checked first: a request that would be refused is refused whatever ETag it sends, with
`paused` before `class_table_frozen` and `not_allowed`.

#### Scenario: An old ETag after freezing
- **WHEN** B sends the ETag of A's class table after A turned the live class table off
- **THEN** the response is 403 `class_table_frozen`, not 304

#### Scenario: Paused and frozen at once
- **WHEN** A's course sync is off and A's live class table is off for B
- **THEN** B's request gets 409 `paused`

### Requirement: With the live class table off the backend serves no class table

While a student's `live_class_table` is off for a pen pal, that pen pal's request for the class
table SHALL get 403 `class_table_frozen`. The backend SHALL keep no earlier copy to serve.

#### Scenario: Frozen
- **WHEN** A turns `live_class_table` off for B and then drops a course
- **THEN** B's request gets 403 `class_table_frozen`, and B's device still holds the class table
  it last read

### Requirement: Clubs act apart; assignments follow the class table

While a student's `clubs` is on for a pen pal, the backend SHALL serve that pen pal the clubs the
student subscribes to, each by its ID with the student's colour, also while the live class table
is off, and SHALL answer 403 `not_allowed` while `clubs` is off. Assignments name courses, so
while the live class table is off the assignments request SHALL get 403 `class_table_frozen`
whatever `assignments` says.

#### Scenario: Clubs off
- **WHEN** A's `clubs` is off for B
- **THEN** B's request for A's clubs gets 403 `not_allowed`

#### Scenario: Clubs on, live class table off
- **WHEN** A's `clubs` is on and `live_class_table` is off for B
- **THEN** B reads A's clubs and gets 403 `class_table_frozen` for the class table

#### Scenario: A course added after freezing
- **WHEN** A turns `live_class_table` off for B, leaves `assignments` on and then adds a course
- **THEN** B's request for A's assignments gets 403 `class_table_frozen`, so B learns nothing of
  the new course

### Requirement: A pen pal's assignments carry what the teacher set and whether it is done

While a student's `assignments` is on for a pen pal, the backend SHALL serve that student's
assignments of courses on their shared class table: Moodle's ID for it, the term, the course
number, title, due and cut-off times, the description as plain text, and whether it is done, by
submission or by the student's own mark. It SHALL send no attachment, grade, grading status, note of the student's or Moodle link.

#### Scenario: What is sent
- **WHEN** A has an assignment with a description holding an image and a file link, a grade and a
  note A wrote
- **THEN** B reads its title, times, the description's text and its done state, and none of the
  image, link, grade or note

### Requirement: An assignment's text and times are the backend's own reading

The title, description and times of an assignment served to a pen pal SHALL be the ones the
backend itself read from Moodle for that assignment, never ones an app uploaded and never a time
of the student's own extension.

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
none the owner ignored or archived by itself, and SHALL answer 403 `not_allowed` while the owner's
`assignments` is off for that pen pal. The response SHALL carry an ETag.

#### Scenario: An ignored course
- **WHEN** A ignores the assignments of CS3001301
- **THEN** B reads no assignment of CS3001301

#### Scenario: One ignored assignment
- **WHEN** A ignored one assignment of CS3001301
- **THEN** B reads CS3001301's other assignments and not that one

#### Scenario: Not allowed
- **WHEN** A's `assignments` is off for B and B asks for A's assignments
- **THEN** the response is 403 `not_allowed`

#### Scenario: Unchanged
- **WHEN** B sends the ETag of A's assignments and none changed
- **THEN** the response is 304

### Requirement: One list read tells what changed

The list of a student's pen pals SHALL carry, for each, a version of their class table, one of
their clubs and one of their assignments as that caller may read them, and an ETag over the whole
list. Each of the three reads SHALL say which version it answers with. A version SHALL
change exactly when what that caller would read changes.

#### Scenario: Nothing changed
- **WHEN** a student sends the list's ETag and no pen pal, switch or version changed
- **THEN** the response is 304

#### Scenario: One pen pal dropped a course
- **WHEN** one of a student's pen pals drops a course
- **THEN** the next list read is 200, that pen pal's class table version differs, their assignments
  version too when the course had assignments, and every other pen pal's versions are as before

### Requirement: Either student ends the pairing for both

A student SHALL be able to end a pairing. From that moment neither SHALL read the other's data,
the pairing SHALL be gone from both lists, and the backend SHALL keep nothing of it but the line
that lets a restore from a backup end it again. However a pairing ends, the backend SHALL also
take its nickname, section and place out of both students' `pen_pals` documents, and every way of
writing that document SHALL leave out pairings that are not the writer's.

#### Scenario: Ending
- **WHEN** A ends the pairing with B
- **THEN** B's next list read has no A and B's requests for A's data get 404

#### Scenario: Ended twice
- **WHEN** the ending request is retried after its answer was lost
- **THEN** the second answer is also a success

#### Scenario: A document written by a device that was offline
- **WHEN** B's phone, offline during the ending, later writes a `pen_pals` document still naming
  the pairing, by an ordinary write or by a first upload
- **THEN** the backend stores it without that pairing's entries

#### Scenario: The other student's account is deleted
- **WHEN** A's account is deleted
- **THEN** B's `pen_pals` document no longer holds the pairing's nickname

#### Scenario: Restored from a backup
- **WHEN** the database is restored from a backup taken before A ended the pairing with B
- **THEN** the restore ends that pairing again before the backend serves anyone

#### Scenario: A switch turned off after the backup
- **WHEN** the database is restored from a backup taken before A turned `assignments` off for B
- **THEN** the restore turns every switch of every pairing off before the backend serves anyone,
  and each student turns on again what they want shared

#### Scenario: Pairing again
- **WHEN** A and B pair again later
- **THEN** it is a new pairing with the default switches and no nickname

### Requirement: TigerSync off pauses a pairing

While a student's course sync is off, or their account is not active, their pairings SHALL stay
and SHALL be listed as paused, with which of the two students is the cause, and neither student SHALL be served the other's
class table, clubs or assignments, whatever rows the backend still holds. When one of their
devices has TigerSync and course sync on again the pairings SHALL work as before, with their
switches.

#### Scenario: Course sync off, courses still held
- **WHEN** A has TigerSync on and course sync off on every device, while the backend still holds
  the courses A's phone uploads for reminders
- **THEN** B sees A as paused and gets 409 `paused`, neither those courses nor an empty class table

#### Scenario: One of two devices
- **WHEN** A turns TigerSync off on the phone and leaves it on on the tablet
- **THEN** A's pairings are not paused

#### Scenario: A device that was never signed out
- **WHEN** A stopped using an old phone without signing out of it, with TigerSync on there
- **THEN** A's pairings are not paused by turning TigerSync off on the new phone alone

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
an operator end one pairing after giving a reason, recorded in the audit log with the operator, as
the portal's other actions on a student are. It SHALL show no switch and no nickname. Ending SHALL
act as when a student ends it.

#### Scenario: Ended by an operator
- **WHEN** an operator ends the pairing of A and B and gives a reason
- **THEN** the pairing is gone for both, and the audit log holds the operator, the reason and the
  two students in the form it keeps students in

### Requirement: Nickname, order and section are the student's own

The nickname a student gives a pen pal or themselves, the order of their class table list and each
pen pal's section SHALL sync between that student's own devices as the `pen_pals` settings document
and SHALL never be sent to a pen pal. An imported class table SHALL stay on the device it was
imported on.

#### Scenario: A new phone
- **WHEN** a student signs in on a new phone
- **THEN** their pen pals are listed with the nicknames, order and sections of the old phone, and
  the imported class tables of the old phone are not there

### Requirement: An operator does not read nicknames, and only the backend removes entries

The portal SHALL show a nickname nowhere: its view of a student's settings documents SHALL leave
the `pen_pals` document's contents out. The backend stores the document as it stores every settings
document, so this is a rule about what the apps and the portal show, not about its database. The apps SHALL keep that document's entries of pen pals they do not know yet; only the backend
removes an ended pairing's.

#### Scenario: An operator inspects a student's synced data
- **WHEN** an operator opens the settings documents of a student who nicknamed a pen pal
- **THEN** the `pen_pals` document is listed without its contents

#### Scenario: A pen pal one device does not know yet
- **WHEN** the phone nicknamed a pen pal made a minute ago and the tablet, whose list is older,
  writes the document
- **THEN** the new pen pal's nickname is still in it

### Requirement: The apps show a pairing code and pair from one

The iOS and iPadOS app SHALL show a pairing code as a QR code and as a link to send, and while a
code is on screen SHALL ask the backend every 2 seconds what became of it. A user who scans such a
code or opens such a link SHALL first see who its owner is, by name and student ID, and a
confirmation; the student showing the code SHALL then see who asks, and a confirmation. Only after
both confirmed SHALL each see the step for a nickname.

#### Scenario: Shown and scanned
- **WHEN** B scans the code on A's screen and confirms, and A confirms on seeing B's name
- **THEN** within a few seconds both phones show the nickname step, without a push

#### Scenario: Scanned in the scanner
- **WHEN** B reads A's pairing code in the scanner, by camera, photo or typed link
- **THEN** the scanner closes, the class table is shown and the confirmation stands over it; once
  B confirms, the alert's title says B waits for A to accept

#### Scenario: Ended by the other student
- **WHEN** A ends the pairing and B, looking at A's class table, pulls to refresh
- **THEN** A's class table goes from B's list without an error

#### Scenario: A link opened out of curiosity
- **WHEN** B opens a pairing link and closes the confirmation without confirming
- **THEN** nobody is asked, nobody is paired and A reads nothing of B

### Requirement: Sharing a class table opens the pairing code

The class table's share action SHALL open the pairing code's screen. Under the QR code that screen
SHALL show the student's school name and student ID, never a nickname, and it SHALL hold the
scanner, which reads a pairing code and a class table share code alike.

#### Scenario: Sharing from the class table
- **WHEN** 王小明 B11234567, who named their own row 小明, picks the class table's share action
- **THEN** the pairing code's screen opens, and under its QR code stands 王小明 B11234567

#### Scenario: A share code under the same scanner
- **WHEN** a student opens the scanner on the code's screen and scans a class table share code
- **THEN** the class table is imported as before

### Requirement: Leaving the code's screen takes the code back

On closing the code's screen the app SHALL take the code back; switching to another app to send
the link is not closing it, and the app SHALL go on asking about the code when it returns. When it
cannot reach the backend the code lives out its 10 minutes, during which nobody is paired without
this student's confirmation.

#### Scenario: Sending the link from another app
- **WHEN** A switches to a messaging app to send the link and comes back a minute later
- **THEN** the code is still live, and A's screen shows B's request if B has asked and is waiting

#### Scenario: The one showing the code is not looking
- **WHEN** A sent the link and closed the code's screen before B confirmed
- **THEN** B is told the link no longer works and nobody is paired

#### Scenario: The one showing the code lost the connection
- **WHEN** A sent the link and A's app was closed without reaching the backend, and B confirms
- **THEN** B waits until the code expires and nobody is paired, since A never confirmed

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
sections. A pen pal's row SHALL carry the list's detail button, which tells it from an imported
class table; the button, and a tap on the row beside the name, SHALL open that pen pal's switches,
headed by their school name and student ID whatever their nickname.

#### Scenario: Two kinds in one section
- **WHEN** the student drags an imported class table above a pen pal
- **THEN** the list keeps that order, and only the pen pal carries the detail button

#### Scenario: Opening a pen pal
- **WHEN** the student taps the detail button of pen pal 阿明, or their row beside the name
- **THEN** the switches open under 王小明 B11234567

### Requirement: A student ends a pairing from the pen pal's switches

The screen of a pen pal's switches SHALL offer to end the pairing, after asking once, and on
ending the app SHALL remove the pen pal as it does one the list no longer holds.

#### Scenario: Ending from the app
- **WHEN** the student ends the pairing with 阿明 and confirms
- **THEN** 阿明 is gone from the list and their shared class table from the device

### Requirement: Every row's nickname can be edited, and a row without one shows who it is

A tap on the student's own row or on an imported class table, and a tap on a pen pal's name,
SHALL edit that row's nickname. A row without a nickname SHALL show the school's name alone, which
the class table's header has room for beside the term, or the student ID when no name is known,
and the nickname field SHALL show the same as its placeholder.

#### Scenario: Clearing a nickname
- **WHEN** the user clears the nickname of pen pal 王小明 B11234567
- **THEN** the row shows 王小明

#### Scenario: The student's own row
- **WHEN** the user gives their own row a nickname
- **THEN** it shows on this student's devices and nowhere else

### Requirement: A shared class table is shown like an imported one, with what its owner allows

The app SHALL show a shared class table through the screens of an imported class table, looking
its courses up at the school, with the owner's colours, and SHALL draw the owner's subscribed clubs
when allowed. Nothing on it SHALL be editable.

#### Scenario: Clubs allowed
- **WHEN** a pen pal allows clubs and subscribes to a club with an activity this week
- **THEN** their shared class table draws that activity in the pen pal's colour for the club

### Requirement: A pen pal's assignments show in the course sheet

When allowed, the app SHALL list the owner's assignments that are not done in a course's sheet of
their shared class table, by title and due time as it lists the student's own, and SHALL mark such
a course as it marks the student's own. Tapping one SHALL show its description in the app, since
the viewer cannot open it in Moodle.

#### Scenario: An assignment not done
- **WHEN** a pen pal who allows assignments has one not done in CS3001301
- **THEN** CS3001301 on their shared class table carries the mark, its sheet lists the assignment
  with its title and due time, and tapping it shows its description

#### Scenario: An assignment done
- **WHEN** the pen pal has submitted it
- **THEN** the sheet does not list it and the mark is gone, as for the student's own

#### Scenario: Assignments not allowed
- **WHEN** the pen pal does not allow assignments
- **THEN** the course sheet shows no assignment section for them and no mark

### Requirement: The apps refresh pen pals with one conditional read

On launch, on return to the app and on pull to refresh, the app SHALL read the list with its ETag
and SHALL then read each class table, club list and assignment list whose version differs from
the one it last applied. An answer SHALL be applied only if it was asked for this account and the
newest list still holds that pen pal and still shows them allowing it, and the app SHALL record
the version the answer itself names.

#### Scenario: A quiet day
- **WHEN** the app returns to the foreground and nothing changed
- **THEN** it makes one request, answered 304

#### Scenario: A club the pen pal subscribed to
- **WHEN** a pen pal who allows clubs subscribes to another club
- **THEN** the list's clubs version for them changes and the app reads their clubs again

#### Scenario: An answer that arrives late
- **WHEN** the app asked for a pen pal's assignments, the pen pal then turned assignments off, a
  list read dropped what the app kept of them, and the first answer arrives after that
- **THEN** the answer is discarded

#### Scenario: Changed between the list and the read
- **WHEN** the list names clubs version V1, the pen pal changes a club's colour, and the read then
  answers with version V2
- **THEN** the app records V2, so a later list naming V1 or V3 makes it read again

#### Scenario: A read that failed
- **WHEN** the list was read but a changed class table's read timed out, and the next list read is
  304
- **THEN** the app reads that class table again, since it never applied the version the list holds

### Requirement: The apps say when a shared class table is not current

A shared class table the backend no longer serves SHALL stay on the device as last read, shown
with the date it was read when its owner turned the live class table off and as paused when its
owner's pairings are paused.

#### Scenario: Frozen
- **WHEN** a pen pal turned their live class table off last week
- **THEN** their class table shows as it was then, with that date

#### Scenario: Paused
- **WHEN** a pen pal turned TigerSync off
- **THEN** their class table shows as last read, marked as paused

### Requirement: The apps keep clubs and assignments only while they could read them

The app SHALL keep a pen pal's clubs only while the list shows them allowed and the pairing not
paused, and their assignments only while the list shows them allowed, the pairing not paused and
the live class table on. When a list read shows otherwise it SHALL delete what it kept of them at
once, with the version it had applied. Only the class table stays as last read.

#### Scenario: Clubs turned off after freezing
- **WHEN** a pen pal turns the live class table off and clubs off, and the student's app refreshes
- **THEN** the class table stays as last read and the pen pal's clubs are no longer drawn

#### Scenario: Frozen with assignments still on
- **WHEN** a pen pal turns the live class table off and leaves assignments on
- **THEN** after the next refresh the class table stays as last read and shows no assignment

#### Scenario: Clubs turned off and on again, unchanged
- **WHEN** a pen pal turns clubs off, the student's app refreshes, and the pen pal turns clubs on
  again without changing a club, so the list names the clubs version it named before
- **THEN** the app reads the pen pal's clubs again, since it holds no applied version of them

### Requirement: Turning one's own course sync off pauses pen pals, with the backend's word

A device SHALL read pen pals only while its own TigerSync is on. With it off the device SHALL list
its pen pals as paused and show no shared class table at all, unlike a pairing paused by the pen
pal, whose class table stays as last read. The list SHALL say whether the reading device is the
only one of the student's with TigerSync and course sync both on. While the student has pen pals
the app SHALL ask before turning TigerSync or its course sync off on that device, or when the
backend did not say, and SHALL then turn either off only once the backend has confirmed it. On any
other device the switch SHALL go off without a question, as the pairings stay as they are.

#### Scenario: Turning TigerSync off
- **WHEN** a student with pen pals turns TigerSync off on their only device
- **THEN** the app asks first, and after it is off their pen pals are listed as paused

#### Scenario: Turning TigerSync off on one of two devices
- **WHEN** a student with pen pals turns TigerSync off on the phone while the tablet has TigerSync
  and course sync on
- **THEN** the phone asks nothing and lists its pen pals as paused, and the tablet shows them as
  before

#### Scenario: Turning TigerSync off without a connection
- **WHEN** a student with pen pals turns TigerSync off while the backend cannot be reached
- **THEN** TigerSync stays on and the app says it could not be turned off

#### Scenario: Turning course sync off
- **WHEN** a student with pen pals turns the course sync switch off on their only device
- **THEN** the app asks and waits for the backend as it does for TigerSync

### Requirement: Pairing replaces an imported class table of the same student

When the list holds a pen pal whose class table the device holds as an imported one, the app
SHALL replace the imported entry with the pen pal, keeping its place and section and, unless the
`pen_pals` document already has a nickname for that pen pal, its nickname. The imported copy is
then gone for good, also after the pairing ends. Importing a share code of a
student who is a pen pal SHALL add nothing and leave the pen pal as it is.

#### Scenario: Paired and ended before the other looked
- **WHEN** A accepts and ends the pairing before B's app reads the outcome, so B reads `paired`
  for a pairing the list does not hold
- **THEN** B's app shows no nickname step and keeps the imported class table it had of A

#### Scenario: Paired on the phone, imported on the tablet
- **WHEN** a student pairs on the phone with someone whose class table the tablet holds as an
  imported one named 阿明, and the phone gave the pen pal no nickname
- **THEN** after the tablet's next refresh its row is the pen pal, still 阿明 and in its place

#### Scenario: An old share code of a pen pal
- **WHEN** a student scans a share code of someone who is already their pen pal
- **THEN** the app says they are a pen pal, and the shared class table is not replaced by the copy

#### Scenario: From a copy to a pen pal
- **WHEN** a student who imported B11234567's class table as 阿明, second in the list, pairs with
  B11234567
- **THEN** the list has one row for them, still 阿明 and still second, now a pen pal

### Requirement: An ended pairing and a sign-out leave the device

When the list no longer holds a pen pal, the app SHALL delete what it kept of them at that
refresh and SHALL stop showing it everywhere: a class table screen showing it returns to the
student's own, and widgets and the Watch are written again without it. On sign-out it SHALL delete
every pen pal's data from the device, and after the next sign-in SHALL restore the pen pals from
the backend once TigerSync is on on that device.

#### Scenario: Signing out and in again
- **WHEN** a student with pen pals signs out, signs in again and turns TigerSync on
- **THEN** nothing of a pen pal was on the device in between, and the pen pals come back with their
  nicknames, order and sections

#### Scenario: Ended while it is on screen
- **WHEN** the refresh that finds the pairing ended runs while that shared class table is shown
- **THEN** the screen shows the student's own class table, and no widget keeps the pen pal's

#### Scenario: Ended while offline
- **WHEN** a pen pal ends the pairing while the student's phone is offline
- **THEN** the class table stays until the phone's next refresh online, and is deleted then

### Requirement: Share codes and imported class tables stay as they are

The app SHALL keep importing class tables by share code as before this change, with TigerSync on
or off. It SHALL show a student's own share code from the class table's settings, as exporting the
class table, and no longer from the class table's menu, which SHALL hold no import item either:
the scanner is on the pairing code's screen, in the class table page's switcher and behind a long
press of the Home tab. An imported class table SHALL not change by itself; importing a newer code
of the same student replaces it, as before.

#### Scenario: Exporting a share code
- **WHEN** a student opens the class table's settings and picks exporting the class table
- **THEN** the share code's screen opens as it did from the menu before this change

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
