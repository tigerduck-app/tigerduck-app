# Spec Delta

## Purpose

Which backend feeds a caller must be signed in to read, what each caller is served from them, and
how the apps ask for them, so that what the school tells its students reaches only students.

## ADDED Requirements

### Requirement: A session is served the course changes of the courses it lists

`GET /calendar/course-changes` called with a session and a `courses` parameter, a comma-separated
list of course numbers, SHALL return only the changes whose course number is in the list. Under
enforcement a session without the parameter SHALL get none. The response SHALL keep its shape, its
`kinds` rule and its note fallback.

#### Scenario: Listed courses
- **WHEN** a signed-in student asks with `courses=CS3001301,EE2002701` and the term holds changes
  for CS3001301, EE2002701 and MA1001302
- **THEN** the response lists the changes of CS3001301 and EE2002701 and none of MA1001302

#### Scenario: No courses listed, under enforcement
- **WHEN** a signed-in student asks without `courses` while enforcement is on
- **THEN** the response is 200 with an empty list of changes

#### Scenario: TigerSync off
- **WHEN** a signed-in student whose TigerSync is off asks with the courses of their class table
- **THEN** the response lists those courses' changes, as for any other student

#### Scenario: A course number the term does not have
- **WHEN** the list holds a course number no change of the term carries
- **THEN** it adds nothing to the response and is no error

### Requirement: One request lists at most 500 courses

A request whose `courses` parameter lists more than 500 course numbers SHALL get 400 with the error
`too_many_courses` and no change. The limit bounds the size of a request; it is not what keeps a
course's changes from a caller.

#### Scenario: Over the limit
- **WHEN** a signed-in student asks with 501 course numbers
- **THEN** the response is 400 `too_many_courses`

### Requirement: A session's course changes are cached for that caller only

A response to a session SHALL be marked private, both kinds of response SHALL vary by the
`Authorization` header, and the ETag of a response to a session SHALL cover the listed courses.

#### Scenario: A course joins the list
- **WHEN** a student sends the ETag of an earlier response on a request that lists one more
  course, and that course has changes
- **THEN** the response is 200 with that course's changes, not 304

#### Scenario: Nothing changed
- **WHEN** a student sends the ETag of their last response with the same list and no change was
  edited
- **THEN** the response is 304

### Requirement: A bad session is refused, never served as no session

A request to these feeds whose `Authorization` header is present but not a live session SHALL get
401, before and after enforcement, and a request from an app older than its minimum version SHALL
get 410, as on every signed-in route.

#### Scenario: An expired access token before enforcement
- **WHEN** a client sends an expired access token to `GET /calendar/course-changes` while
  enforcement is off
- **THEN** the response is 401, not the whole term

### Requirement: Before enforcement a released app is served as today

While enforcement is off, the three bulletin routes called without an `Authorization` header, and
`GET /calendar/course-changes` called without the `courses` parameter, with or without a session,
SHALL answer as they did before this change.

#### Scenario: A released app
- **WHEN** iOS 4.1.2 asks for course changes without a session while enforcement is off
- **THEN** it gets the whole term, publicly cacheable for five minutes

#### Scenario: A released app that sends its session
- **WHEN** a released app that happens to send a session asks without `courses` while enforcement
  is off
- **THEN** it gets the whole term too

### Requirement: Under enforcement the feeds need a session

While enforcement is on, `GET /calendar/course-changes`, `GET /bulletins`, `GET /bulletins/{id}`
and `GET /bulletins/taxonomy` SHALL answer 401 to a request without a session, on every API
version that serves them, once a copy a shared cache stored before enforcement has aged out, at
most five minutes. `GET /calendar/semesters`, `GET /app-home`, `/links/{name}`, the TLS pin
document, sign-in, anonymous device registration, anonymous crash reports and the health routes
SHALL stay open.

#### Scenario: A stranger
- **WHEN** a request without a session asks for `GET /bulletins` under enforcement
- **THEN** the response is 401 with no bulletin in it

#### Scenario: The academic calendar
- **WHEN** a request without a session asks for `GET /calendar/semesters` under enforcement
- **THEN** it is answered as before

### Requirement: Under enforcement a device that is not signed in gets no bulletin push

While enforcement is on, the backend SHALL send a bulletin push only to a device that has a live
session at the moment of sending, on every path that sends one, pushes queued before enforcement
included.

#### Scenario: A signed-out phone
- **WHEN** a bulletin matching a signed-out device's rules is published under enforcement
- **THEN** that device gets no push, and gets them again after its student signs in

#### Scenario: A device whose session ran out
- **WHEN** a device still registered to a student, with a working push token, has no live session
- **THEN** it gets no bulletin push under enforcement

### Requirement: The Apple apps ask for course changes with their session and their courses

While a student is signed in, the iOS, iPadOS and macOS app SHALL send that student's session on
the course change feed and SHALL list the course numbers, in the current term, of every class
table it can show: the student's own, each imported class table and each shared class table. Past
500 it SHALL list the student's own first and then each class table's in the order of the class
table list, up to 500. While nobody is signed in it SHALL not ask.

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

#### Scenario: Signed in with TigerSync off
- **WHEN** a signed-in student with TigerSync off opens the class table
- **THEN** the app asks with the session and their courses and shows their changes

### Requirement: A signed-in student has a session with TigerSync on or off

While a student is signed in to the school and the app holds no live TigerDuck session, the app
SHALL sign in to the backend again by itself, with TigerSync on or off. Until that succeeds the
app SHALL keep the course changes it has and bulletins SHALL say they could not be loaded.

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
student signs in, the app SHALL drop them and their ETag.

#### Scenario: Another student signs in
- **WHEN** student A signs out and student B signs in on the same device
- **THEN** no course change fetched for A is shown to B, and B's first request carries no ETag
