# Proposal

## Why

Anyone who knows the URL can read every course change of the term and every school bulletin from
the backend, with no sign-in. The owner wants what the school tells its students to reach only
students: both need a TigerDuck session, and course changes are asked for by course, so no caller
takes the whole school's in one request.

## What Changes

- `GET /calendar/course-changes` takes a `courses` parameter. With a session it returns the
  changes of the listed courses only, at most 500 a request. The apps list the courses of every
  class table they show: the student's own, imported ones and pen pals' shared ones.
- **BREAKING** (at enforcement): `GET /calendar/course-changes`, `GET /bulletins`,
  `GET /bulletins/{id}` and `GET /bulletins/taxonomy` answer 401 without a session, and devices
  that are not signed in stop getting bulletin pushes.
- The change arrives in three steps so no released app breaks: the backend first serves both
  kinds of request, then the apps ship versions that send their session, and two weeks after both
  are in the stores the backend enforces and the minimum app versions rise.
- The Apple apps send their session and their courses on the course change feed, send their
  session on the bulletin routes, keep the stored course changes per account, and show bulletins'
  signed-out state instead of asking without a session.

Out of scope:

- Deciding on the backend which courses a student may ask about. A signed-in student can add any
  course to their class table by hand, so a rule by enrollment would keep nobody out and would
  take course changes from students whose TigerSync is off and from imported class tables.
- `GET /calendar/semesters`, `GET /app-home`, `/links/{name}`, the TLS pin document, sign-in,
  anonymous device registration, anonymous crash reports and the health routes stay public.
- The Android app's part, which its maintainer schedules. The F-Droid flavour goes without course
  changes and bulletins (its maintainer's decision, 2026-12-09).

## Capabilities

### New Capabilities
- `feed-access`: which backend feeds need a session, what a caller is served from them, and how
  the apps ask for them signed in and signed out.

### Modified Capabilities

None. The kinds, the note fallback and the ETag by kinds of `course-changes` hold for whatever
changes a caller is served.

## Impact

- Backend (`tigerduck-backend`): `server/routes/academic_calendar.py`,
  `server/routes/bulletins_feed.py`, the anonymous bulletin fan-out in `server/bulletins/`, one
  setting, `docs/api-v4.md`, `server/AGENTS.md`. No migration.
- Apple apps: `swift/TigerDuck/School/Calendar/CourseChanges.swift`,
  `swift/TigerDuck/School/Bulletins/BulletinAPIClient.swift`, the stored course changes' keys in
  `swift/TigerDuck/App/AppDefaults.swift`, `swift/TigerDuck/Account/SignOutPlan.swift`, the
  bulletins screens' signed-out state.
- Decision record 0033, which amends 0031: its feed is no longer public.
- Android: sends its session from its next minor release, in the stores no earlier than
  2026-12-23, so enforcement comes no earlier than 2027-01-06.
