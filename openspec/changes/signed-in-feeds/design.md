# Design

## Context

See proposal.md for why. What shapes the approach:

- `GET /calendar/course-changes` (`server/routes/academic_calendar.py`) returns the whole term to
  anyone, `public, max-age=300`, with an ETag over the listed kinds and each change. The same
  handler serves `/v3` and `/v4`. Each change carries a course number and no person.
- The three bulletin routes (`server/routes/bulletins_feed.py`) are open too, and a device that
  is not signed in registers at `POST /devices/anonymous` and gets bulletin pushes through the
  anonymous fan-out in `server/bulletins/`.
- Every signed-in student has a session whether or not TigerSync is on: turning TigerSync off
  keeps the token.
- iOS 4.1.2 and the released Android app ask for both feeds without a session. The iOS app keeps
  one copy of the course changes for the device (`Defaults courseChangesCache`,
  `courseChangesETag`) and filters it by course number on the device, for the student's own class
  table and for an imported one alike (`School/Calendar/CourseChanges.swift`).
- After onboarding the app runs signed out too, and several screens already have a signed-out
  state.
- `require_user` (`server/auth/dependencies.py`) checks the session and refuses an app older than
  its channel's minimum with 410.

## Goals / Non-Goals

**Goals:**

- No course change and no bulletin leaves the backend without a session, once enforced.
- A request names the courses it wants, in a body the backend does not log.
- No released app loses anything before its replacement has been in the stores two weeks.
- Imported class tables and students with TigerSync off keep their course changes.

**Non-Goals:**

- Keeping a signed-in student from reading a course they do not take.
- A new API version.

## Decisions

### D1. The caller lists its courses; the backend does not decide them

A session asks with `POST /calendar/course-changes` and a body of `{term, kinds, courses}`, and
gets the changes of those courses in that term. `GET /calendar/course-changes` stays what it is
for released apps until enforcement.

Lost: filtering by the courses the backend holds for the caller (`user_courses`). It would return
nothing to a student whose course sync is off, and nothing for an imported class table, which
never reaches the backend. It would also keep nobody out, since a signed-in student can add any
course to their class table by hand and the owner allows that.

Lost: the backend's courses plus a list for the rest. Two rules where one does the same.

### D2. The list travels in a body

The backend logs each request's address. A list in the address would put, beside the caller's
session, the courses of every class table the caller holds, an imported one's included, into those
logs; in a body it is not logged, and its length is no proxy's concern. The route answers a POST
as a read: it changes nothing and may be sent again. HTTP gives a conditional POST no "not
modified" answer, so the body names the version the app holds and the answer says `unchanged`.

The cap is 2000 course numbers, far past fifty pen pals of ten courses each, and bounds a
request's size and nothing else: the school's course numbers are public, so a signed-in caller who
lists them reads every change, which D1 accepts. Past 2000 the app lists the student's own courses
first and each class table's in the order of the list. It lists only well-formed course numbers;
one added by hand can be free text.

Lost: a `courses` parameter on the GET. The list would be logged, and 500 numbers of up to 64
characters do not fit a request line.

Lost: splitting a longer list over several requests. Each part needs its own stored answer and
version, for a case no student is expected to reach.

### D3. One setting turns enforcement on

`feeds_require_session`, off by default, a row of `system_settings` read through a short cache as
the minimum app versions are, so turning it on or off needs no restart. Off: the four GET routes
answer a request without `Authorization` as before this change, and the course change GET also a
request with one. On: without `Authorization` they answer 401, the course change GET lists nothing
to a session, and no bulletin push goes to a device without a live session. A request that carries
`Authorization` goes through `require_user` in both states, by a dependency of its own that calls
it only when the header is there. The POST of D1 needs a session in both states.

Lost: a setting from the environment. Changing one needs a restart, and the switch must also be
the rollback.

Lost: a second deploy for enforcement. The day is set by the Android release and by the owner, not
by a code change, and the rollback is the same switch.

Lost: enforcing by raising the minimum app version alone. A request without a session carries no
version to compare.

### D4. Per-caller caching

The POST's response carries `Cache-Control: private, no-store` and, in its body, a version over
the term, the listed kinds, the sorted list of courses and each returned change. The four GET routes' answers
carry `Vary: Authorization`, so a shared cache in front of the backend never hands the public copy
to a request with a session or the reverse.

### D5. The app's list and its stored copy

The app builds the list from the course numbers, in the current term of its academic calendar, of
the student's own class table, every imported class table and every shared class table, sorted and
without repeats, and names that term in the request, so a phone whose calendar is a term behind is
answered for the term it asked about. It stores the term and the list's hash beside the version
and names the version only when both match, so another term or a longer list always gets a full
answer. The stored feed and its keys move to per-account keys, written
with the `SignIn` they were read for (decision record 0029), and are dropped on sign-out with the
rest of the account's data (`Account/SignOutPlan.swift`). The old device-wide keys are deleted by
an entry in `Migrations/`, and `docs/account-state.md` gets the new rows.

The refresh today joins a request already out and stores its answer whatever happened meanwhile
(`CourseChanges.refresh`). An answer is now stored only under the account, term and list it was
asked with, and a list that changed while a request was out starts another. The demo account
writes its own feed into the same store (`Account/Demo/DemoAccount.swift`) and moves with it.

The list holds an imported class table's course numbers of the current term, without its student
ID and without saying which class table they are from. That is the one thing of an imported class
table that reaches the backend (decision records 0033 and 0034).

Lost: one request per class table. A launch would make as many requests as there are pen pals.

### D6. Bulletins signed out

The bulletin client stops sending without a session. Signed out, the bulletins screens show the
signed-out state the app already has for its other school screens, and a bulletin notification
opened signed out lands there. Under enforcement no new bulletin push reaches a signed-out device.

Lost: keeping bulletin pushes for signed-out devices. A push's title is the bulletin's, so the
bulletins would still leave the backend without a session.

Two paths send bulletin pushes: the anonymous fan-out, and the signed-in one, which today sends to
a device with a working push token whether or not it still has a live session
(`server/push/session_reauth.py` knows such devices). Under enforcement both check for a live
session when handing a push to the push service. An operator's custom push recorded as a bulletin
(`keeps_record`) carries a bulletin and follows the rule; one that is not recorded is the
operator's own text and is not changed. The check is the backend's view at that moment: a device
signed out with no connection keeps its session on the backend until the sign-out arrives, and a
push already handed over can still be delivered.

### D6a. A session whatever TigerSync says

The app signs in to the backend by itself whenever it has school credentials and no session
(`Account/BackendSignIn.swift`), with TigerSync on or off; only the prompt to sign in again is tied
to TigerSync (`AuthService.asksToSignInAgain`). What is new is that the feeds wait on it: a refresh
that finds no session leaves what the app has, and runs again when the session arrives.

### D7. Order of release

1. Backend with D1 to D4, the setting off.
2. iOS and Android versions that send their session and their courses.
3. Two weeks after both are in the stores, and on the owner's word: raise both minimum app
   versions to those versions, then turn the setting on.

## Risks / Trade-offs

- [A student who never updates loses course changes and bulletins at enforcement] → an old app
  asks for them without a session and gets 401, not the 410 that tells it to update; it learns of
  the update only through its signed-in requests, so an old app with TigerSync off just shows
  neither. Two weeks in the stores is the mitigation.
- [The session proves a school Moodle account, not that its holder is a student now] → staff and
  others with such an account already sign in to TigerDuck; the feeds go to whoever can.
- [A signed-in student can read any course's changes] → accepted by the owner; what is kept out
  is a caller without a session and a request for the whole school.
- [A signed-out user loses bulletins] → intended; the signed-out state says to sign in.
- [The setting is turned on early] → turning it off restores the feeds for apps without a
  session; the minimum app versions are a second control and are lowered separately.
- [A shared cache serves a copy from before enforcement] → for the five minutes the public answer
  allows, after the up to a minute a backend process takes to read the setting.
- [An imported class table's current courses reach the backend in the list] → without its student
  and mixed with the viewer's own; the owner chose course changes on imported class tables.

## Migration Plan

Deploy the backend with the setting off; nothing changes for released apps. Release the apps.
Enforce as in D7. Rollback before enforcement: revert the backend pull request. Rollback after:
turn the setting off, and lower the minimum app versions if released apps must work again.
