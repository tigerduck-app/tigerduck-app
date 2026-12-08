# Spec Delta

## Purpose

Which backend feeds a caller must be signed in to read, what each caller is served from them, and
how the apps ask for them, so that what the school tells its students reaches only students.

## ADDED Requirements

### Requirement: A session is served the course changes of the courses it lists

`GET /calendar/course-changes` called with a session SHALL return only the changes whose course
number is in the request's `courses` parameter, a comma-separated list, and none when the
parameter is absent or empty. The response SHALL keep its shape, its `kinds` rule and its note
fallback.

#### Scenario: Listed courses
- **WHEN** a signed-in student asks with `courses=CS3001301,EE2002701` and the term holds changes
  for CS3001301, EE2002701 and MA1001302
- **THEN** the response lists the changes of CS3001301 and EE2002701 and none of MA1001302

#### Scenario: No courses listed
- **WHEN** a signed-in student asks without `courses`
- **THEN** the response is 200 with an empty list of changes

#### Scenario: TigerSync off
- **WHEN** a signed-in student whose TigerSync is off asks with the courses of their class table
- **THEN** the response lists those courses' changes, as for any other student

#### Scenario: A course number the term does not have
- **WHEN** the list holds a course number no change of the term carries
- **THEN** it adds nothing to the response and is no error

### Requirement: One request lists at most 500 courses

A request whose `courses` parameter lists more than 500 course numbers SHALL get 400 with the error
`too_many_courses` and no change.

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

### Requirement: Before enforcement a request without a session is served as today

While enforcement is off, `GET /calendar/course-changes` and the three bulletin routes called
without an `Authorization` header SHALL answer as they did before this change, whatever `courses`
lists.

#### Scenario: A released app
- **WHEN** iOS 4.1.2 asks for course changes without a session while enforcement is off
- **THEN** it gets the whole term, publicly cacheable for five minutes

### Requirement: Under enforcement the feeds need a session

While enforcement is on, `GET /calendar/course-changes`, `GET /bulletins`, `GET /bulletins/{id}`
and `GET /bulletins/taxonomy` SHALL answer 401 to a request without a session, on every API
version that serves them. `GET /calendar/semesters`, `GET /app-home`, `/links/{name}`, the TLS pin
document, sign-in, anonymous device registration, anonymous crash reports and the health routes
SHALL stay open.

#### Scenario: A stranger
- **WHEN** a request without a session asks for `GET /bulletins` under enforcement
- **THEN** the response is 401 with no bulletin in it

#### Scenario: The academic calendar
- **WHEN** a request without a session asks for `GET /calendar/semesters` under enforcement
- **THEN** it is answered as before

### Requirement: Under enforcement a device that is not signed in gets no bulletin push

While enforcement is on, the backend SHALL send bulletin pushes only to devices with a live
session.

#### Scenario: A signed-out phone
- **WHEN** a bulletin matching a signed-out device's rules is published under enforcement
- **THEN** that device gets no push, and gets them again after its student signs in

### Requirement: The Apple apps ask for course changes with their session and their courses

While a student is signed in, the iOS, iPadOS and macOS app SHALL send that student's session on
the course change feed and SHALL list the course numbers, in the current term, of every class
table it can show: the student's own, each imported class table and each shared class table. While
nobody is signed in it SHALL not ask.

#### Scenario: An imported class table
- **WHEN** a signed-in student holds an imported class table with EE2002701 in the current term,
  a course they do not take, and EE2002701 has a cancellation
- **THEN** the request lists EE2002701 and the imported class table shows the cancellation

#### Scenario: A class table is added
- **WHEN** the student imports a class table whose courses were not listed before
- **THEN** the app asks again with the longer list, without waiting for the next launch

#### Scenario: Signed in with TigerSync off
- **WHEN** a signed-in student with TigerSync off opens the class table
- **THEN** the app asks with the session and their courses and shows their changes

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
