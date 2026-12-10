# 0033. Course changes and bulletins need a session, and course changes are asked for by course

Status: accepted. Amends [0031](0031-course-change-kinds-by-client.md), whose feed is no longer
public.

## Context

`GET /calendar/course-changes` and the bulletin routes answered anyone, so the whole school's
course changes and every bulletin could be read without signing in. The owner wants what the
school tells its students to reach only people signed in to TigerDuck with a school account. Every signed-in student has a TigerDuck session,
with TigerSync on or off. The apps show course changes on the student's own class table, on
imported class tables, which never reach the backend, and on pen pals' shared class tables. A
signed-in student may add any course to their class table by hand.

## Decision

- The course change feed and the three bulletin routes need a session. A device that is not
  signed in gets no bulletin push.
- A session asks for course changes by course: a POST names the term and lists course numbers in
  its body, where the backend's request log does not see them, and the answer holds those courses'
  changes only. The app lists the current term's courses of every class table it can show.
- The kinds rule of 0031 is unchanged.
- The backend serves requests without a session as before until both apps' versions that send one
  have been in the stores two weeks; then one setting turns enforcement on and the minimum app
  versions rise.

## Alternatives

- Serve a student only the courses the backend holds for them: a student with TigerSync off and
  every imported class table would get nothing, and since any course can be added by hand the
  rule would keep no signed-in student out.
- Keep the feed public and only cap it: a caller without a session could still read any course.
- Keep bulletin pushes for devices that are not signed in: a push's title is the bulletin's.

## Consequences

- A signed-in caller can read any course's changes by listing it. What is kept out is a caller
  without a session.
- An old app that asks without a session gets 401, not the notice to update.
- Signed out, the app shows no bulletins and asks for no course changes.
- The F-Droid flavour of the Android app, which has no session, goes without both.
- The stored course changes belong to one account and one list of courses.
