# Spec Delta

## Purpose

Which backend feeds a caller must be signed in to read, what each caller is served from them, and
how the apps ask for them, so that what the school tells its students reaches only people signed
in to TigerDuck with a school account.

## ADDED Requirements

### Requirement: A session asks for course changes by course

`POST /calendar/course-changes` with a session and a body of `term`, `kinds` and `courses`, a list
of course numbers, SHALL return only the changes of that term whose course number is in the list,
in the shape, with the `kinds` rule and the note fallback of the feed. Without `term` it SHALL
answer for the current term and say which. The list SHALL travel in the body, never in the
request's address.

#### Scenario: Listed courses
- **WHEN** a signed-in student asks with CS3001301 and EE2002701 and the term holds changes for
  CS3001301, EE2002701 and MA1001302
- **THEN** the response lists the changes of CS3001301 and EE2002701 and none of MA1001302

#### Scenario: No courses listed
- **WHEN** a signed-in student asks with an empty list
- **THEN** the response is 200 with an empty list of changes

#### Scenario: TigerSync off
- **WHEN** a signed-in student whose TigerSync is off asks with the courses of their class table
- **THEN** the response lists those courses' changes, as for any other student

#### Scenario: A course number the term does not have
- **WHEN** the list holds a course number no change of the term carries
- **THEN** it adds nothing to the response and is no error

#### Scenario: Without a session
- **WHEN** the request carries no session
- **THEN** the response is 401, before and after enforcement

### Requirement: One request lists at most 2000 courses

A request whose list holds more than 2000 course numbers SHALL get 400 with the error
`too_many_courses` and no change. The limit bounds the size of a request; it is not what keeps a
course's changes from a caller.

#### Scenario: Over the limit
- **WHEN** a signed-in student asks with 2001 course numbers
- **THEN** the response is 400 `too_many_courses`

### Requirement: A session's course changes are cached for that caller only

The response SHALL be marked private and SHALL carry a version over the term, the kinds, the
listed courses and their changes. A request that names that version in its body SHALL be answered
200 with `unchanged` and no changes when nothing it would return changed.

#### Scenario: A course joins the list
- **WHEN** a student names the version of an earlier response on a request that lists one more
  course, and that course has changes
- **THEN** the response holds that course's changes, not `unchanged`

#### Scenario: Nothing changed
- **WHEN** a student names the version of their last response with the same term and list and no
  change was edited
- **THEN** the response is `unchanged`, with no changes in it

### Requirement: A bad session is refused, never served as no session

A request to these feeds whose `Authorization` header is present but not a live session SHALL get
401, before and after enforcement, and a request with a session from an app older than its minimum
version SHALL get 410, as on every signed-in route.

#### Scenario: An expired access token before enforcement
- **WHEN** a client sends an expired access token to `GET /bulletins` while enforcement is off
- **THEN** the response is 401, not the bulletins

### Requirement: Before enforcement a released app is served as today

While enforcement is off, the three bulletin routes and `GET /calendar/course-changes` called
without an `Authorization` header SHALL answer as they did before this change, and both kinds of
answer of each route SHALL vary by that header.

#### Scenario: A released app
- **WHEN** iOS 4.1.2 asks for course changes without a session while enforcement is off
- **THEN** it gets the whole term, publicly cacheable for five minutes

#### Scenario: A released app that sends its session
- **WHEN** a released app that happens to send a session asks `GET /calendar/course-changes` while
  enforcement is off
- **THEN** it gets the whole term too

### Requirement: Under enforcement the feeds need a session

While enforcement is on, `GET /calendar/course-changes`, `GET /bulletins`, `GET /bulletins/{id}`
and `GET /bulletins/taxonomy` SHALL answer 401 to a request without a session, on every API
version that serves them, within six minutes of the setting being turned on: the time for every
backend process to read it and for a copy a shared cache stored just before to age out. `GET /calendar/course-changes` SHALL then list no change to a session either:
course changes are asked for by course.

#### Scenario: A stranger
- **WHEN** a request without a session asks for `GET /bulletins` under enforcement
- **THEN** the response is 401 with no bulletin in it

#### Scenario: The whole term, signed in
- **WHEN** a signed-in caller asks `GET /calendar/course-changes` under enforcement
- **THEN** the response is 200 with an empty list of changes

### Requirement: What is not school content stays open

`GET /calendar/semesters`, `GET /app-home`, `/links/{name}`, the TLS pin document, sign-in,
anonymous device registration, anonymous crash reports and the health routes SHALL answer without
a session under enforcement as before. The course catalog already needs a session and keeps
needing one.

#### Scenario: The academic calendar
- **WHEN** a request without a session asks for `GET /calendar/semesters` under enforcement
- **THEN** it is answered as before

### Requirement: Under enforcement a device that is not signed in gets no bulletin push

While enforcement is on, the backend SHALL hand a push that carries a bulletin's title or text to
the push service only for a device that has a live session on the backend at that moment. That
holds on every path that sends one: an operator's push that is recorded as a bulletin included, and
pushes queued before enforcement.

#### Scenario: A signed-out phone
- **WHEN** a bulletin matching a signed-out device's rules is published under enforcement
- **THEN** that device gets no push, and gets them again after its student signs in

#### Scenario: A device whose session ran out
- **WHEN** a device still registered to a student, with a working push token, has no live session
- **THEN** it gets no bulletin push under enforcement

#### Scenario: Signed out while offline
- **WHEN** a student signs out with no connection, so the backend has not heard of it
- **THEN** the device may still get a bulletin push until the sign-out reaches the backend, and
  none after

### Requirement: The Apple apps ask for course changes with their session and their courses

While a student is signed in, the iOS, iPadOS and macOS app SHALL ask for course changes with that
student's session, the current term as its academic calendar has it, and the course numbers, in
that term, of every class table it can show: the student's own, each imported class table and each
shared class table. While nobody is signed in it SHALL not ask.

#### Scenario: An imported class table
- **WHEN** a signed-in student holds an imported class table with EE2002701 in the current term,
  a course they do not take, and EE2002701 has a cancellation
- **THEN** the request lists EE2002701 and the imported class table shows the cancellation

#### Scenario: A class table is added
- **WHEN** the student imports a class table whose courses were not listed before
- **THEN** the app asks again with the longer list, without waiting for the next launch

#### Scenario: A class table is added while a request is out
- **WHEN** the student imports a class table while a request with the shorter list is still out
- **THEN** that answer is not stored as the longer list's, and the app asks with the longer list

#### Scenario: A new term on the backend before the phone knows
- **WHEN** the backend's current term has moved on and the phone still holds the earlier term
- **THEN** the answer is for the term the phone asked about, and is stored as that term's

#### Scenario: Signed in with TigerSync off
- **WHEN** a signed-in student with TigerSync off opens the class table
- **THEN** the app asks with the session and their courses and shows their changes

### Requirement: The app lists well-formed course numbers, its own first

The app SHALL list only course numbers of upper-case letters and digits, and past 2000 SHALL list
the student's own first and then each class table's in the order of the class table list.

#### Scenario: A course added by hand with a free-text number
- **WHEN** the student's class table holds a course added by hand whose number is `my seminar`
- **THEN** the request does not list it

### Requirement: A signed-in student has a session with TigerSync on or off

While a student is signed in to the school and the app holds no live TigerDuck session, the app
SHALL sign in to the backend again by itself, with TigerSync on or off, and SHALL ask for the
feeds again once it has a session. Until then it SHALL keep the course changes it has and
bulletins SHALL say they could not be loaded.

#### Scenario: The session was lost with TigerSync off
- **WHEN** a student with TigerSync off has school credentials on the device and no TigerDuck
  session
- **THEN** the app signs in to the backend again on its next refresh and the feeds answer, without
  the student turning TigerSync on

### Requirement: The Apple apps ask for bulletins with their session

While a student is signed in, the app SHALL send that student's session on the bulletin routes.
While nobody is signed in it SHALL send no bulletin request and bulletins SHALL show the app's
signed-out state.

#### Scenario: Signed out
- **WHEN** nobody is signed in and the user opens bulletins
- **THEN** the app shows its signed-out state and sends no bulletin request

#### Scenario: A bulletin push opened signed out
- **WHEN** a signed-out user opens the app from an earlier bulletin notification
- **THEN** the app shows the signed-out state, not an error

### Requirement: Stored course changes belong to one account

The course changes the app keeps SHALL be the signed-in student's. On sign-out, and when another
student signs in, the app SHALL drop them and their version.

#### Scenario: Another student signs in
- **WHEN** student A signs out and student B signs in on the same device
- **THEN** no course change fetched for A is shown to B, and B's first request names no version
