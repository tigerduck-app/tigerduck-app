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
- No request returns the whole school's course changes.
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

Fifty pen pals of eight courses each, all different, are 400 course numbers; nine characters each
with commas come to about 5 KB, inside the 8 KB request line nginx allows by default. Over 500
the answer is 400 `too_many_courses`.

Lost: a POST with the list in its body. It lifts the limit, which nobody needs, and makes the one
read that every launch repeats a non-idempotent method with its own conditional-request handling.

Lost: no cap. One request with every course number of the term would be the whole school again.

### D3. One setting turns enforcement on

`feeds_require_session`, off by default, read per request. Off: a request without `Authorization`
is served as before this change. On: it gets 401, and the anonymous bulletin fan-out sends nothing.
A request that carries `Authorization` goes through `require_user` in both states.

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
list always gets a full answer. The stored feed and its keys move to per-account keys and are
dropped on sign-out with the rest of the account's data (`Account/SignOutPlan.swift`).

Lost: one request per class table. A launch would make as many requests as there are pen pals.

### D6. Bulletins signed out

The bulletin client stops sending without a session. Signed out, the bulletins screens show the
signed-out state the app already has for its other school screens, and a bulletin notification
opened signed out lands there. Under enforcement no new bulletin push reaches a signed-out device.

Lost: keeping bulletin pushes for signed-out devices. A push's title is the bulletin's, so the
bulletins would still leave the backend without a session.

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
- [The setting is turned on early] → turning it off restores every old app at once.

## Migration Plan

Deploy the backend with the setting off; nothing changes for released apps. Release the apps.
Enforce as in D7. Rollback before enforcement: revert the backend pull request. Rollback after:
turn the setting off.
