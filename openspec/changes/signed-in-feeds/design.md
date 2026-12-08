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
- A request names the courses it wants; none returns a term without naming them.
- No released app loses anything before its replacement has been in the stores two weeks.
- Imported class tables and students with TigerSync off keep their course changes.

**Non-Goals:**

- Keeping a signed-in student from reading a course they do not take.
- A new route or API version.

## Decisions

### D1. The caller lists its courses; the backend does not decide them

`courses` is a comma-separated list of course numbers, and a session gets the changes of those.

Lost: filtering by the courses the backend holds for the caller (`user_courses`). It would return
nothing to a student with TigerSync off, whose courses the backend deletes, and nothing for an
imported class table, which never reaches the backend. It would also keep nobody out, since a
signed-in student can add any course to their class table by hand and the owner allows that.

Lost: the backend's courses plus a list for the rest. Two rules where one does the same.

### D2. A cap of 500 courses on a GET

500 course numbers of nine characters with commas come to about 5 KB, inside the 8 KB request line
nginx allows by default. Over 500 the answer is 400 `too_many_courses`. The cap bounds a request's
size and nothing else: the school's course numbers are public, so a signed-in caller who lists them
in a few requests reads every change, which D1 accepts.

Fifty pen pals with ten courses each, all different, would pass 500. The app then lists the
student's own courses first and each class table's in the order of the list, up to 500, and the
class tables past that show no change.

Lost: splitting a longer list over several requests. Each part needs its own stored answer and
ETag, for a case no student is expected to reach; it can be added when one does.

Lost: a POST with the list in its body. It makes the one read every launch repeats a
non-idempotent method.

### D3. One setting turns enforcement on

`feeds_require_session`, off by default, a row of `system_settings` read through a short cache as
the minimum app versions are, so turning it on or off needs no restart. Off: a request without
`Authorization`, and a request without `courses`, are served as before this change. On: the first
gets 401, the second an empty list, and no bulletin push goes to a device without a live session.
A request that carries `Authorization` goes through `require_user` in both states, by a dependency
of its own that calls it only when the header is there.

Lost: a setting from the environment. Changing one needs a restart, and the switch must also be
the rollback.

Lost: a second deploy for enforcement. The day is set by the Android release and by the owner, not
by a code change, and the rollback is the same switch.

Lost: enforcing by raising the minimum app version alone. A request without a session carries no
version to compare.

### D4. Per-caller caching

A response to a session carries `Cache-Control: private, no-cache` and an ETag that also hashes
the sorted list of courses. Both kinds of response carry `Vary: Authorization`, so a shared cache
in front of the backend never hands the public copy to a session or the reverse.

Lost: keeping `public` for sessions. The URL of two students with the same courses is the same,
and a shared cache would then serve a response without checking the session.

### D5. The app's list and its stored copy

The app builds the list from the course numbers, in the current term, of the student's own class
table, every imported class table and every shared class table, sorted and without repeats. It
stores the list's hash beside the ETag and sends the ETag only when the hash matches, so a longer
list always gets a full answer. The stored feed and its keys move to per-account keys, written
with the `SignIn` they were read for (decision record 0029), and are dropped on sign-out with the
rest of the account's data (`Account/SignOutPlan.swift`). The old device-wide keys are deleted by
an entry in `Migrations/`, and `docs/account-state.md` gets the new rows.

The refresh today joins a request already out and stores its answer whatever happened meanwhile
(`CourseChanges.refresh`). An answer is now stored only under the account and list it was asked
with, and a list that changed while a request was out starts another.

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
session when sending. An operator's custom push is the operator's own text and is not changed.

### D6a. A session whatever TigerSync says

The app signs in to the backend at school sign-in, but asks the student to sign in again after a
lost session only while TigerSync is on (`AuthService.asksToSignInAgain`). The feeds now need the
session with TigerSync off too, so the automatic backend sign-in runs whenever school credentials
are readable and there is no session.

### D7. Order of release

1. Backend with D1 to D4, the setting off.
2. iOS and Android versions that send their session and their courses.
3. Two weeks after both are in the stores, and on the owner's word: raise both minimum app
   versions to those versions, then turn the setting on.

## Risks / Trade-offs

- [A student who never updates loses course changes and bulletins at enforcement] → the raised
  minimum version already tells such an app to update, as it does for sync.
- [A signed-in student can read any course's changes] → accepted by the owner; what is kept out
  is a caller without a session and a request for the whole school.
- [A signed-out user loses bulletins] → intended; the signed-out state says to sign in.
- [The URL nears a proxy's limit] → the cap of 500 keeps it near 5 KB; the app's list holds the
  current term only.
- [The setting is turned on early] → turning it off restores the feeds for apps without a
  session; the minimum app versions are a second control and are lowered separately.
- [A shared cache serves a copy from before enforcement] → for at most the five minutes the public
  answer allows.
- [An imported class table's current courses reach the backend in the list] → without its student
  and mixed with the viewer's own; the owner chose course changes on imported class tables.

## Migration Plan

Deploy the backend with the setting off; nothing changes for released apps. Release the apps.
Enforce as in D7. Rollback before enforcement: revert the backend pull request. Rollback after:
turn the setting off, and lower the minimum app versions if released apps must work again.
