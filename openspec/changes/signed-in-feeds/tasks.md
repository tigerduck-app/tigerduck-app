# Tasks

## 1. Backend PR: sessions and listed courses on the feeds (tigerduck-backend, 4.12.0)

- [x] 1.1 Add the `feeds_require_session` system setting, off by default and read through a short cache, and a dependency that returns the session when `Authorization` is sent (through `require_user`), nothing when it is absent and the setting is off, and 401 when it is absent and the setting is on; verify with tests for the four cases and for an expired token before enforcement
- [x] 1.2 Add `POST /calendar/course-changes` for a session with `{term, kinds, courses}` in the body: only the listed courses' changes of that term, the current term when none is named, 400 `too_many_courses` over 2000, 401 without a session in both states of the setting; keep the GET as today while the setting is off, with or without a session, and make it list nothing to a session under enforcement; verify with tests that fail on `dev`, on `/v3` and `/v4`
- [x] 1.3 Answer the POST with `Cache-Control: private, no-store` and a version over term, kinds, the sorted list and the changes, `unchanged` to a request that names it, and send `Vary: Authorization` from the four GET routes; verify with tests for a longer list, another term, an unchanged request and the `Vary` header of each GET route
- [x] 1.4 Put the three bulletin routes behind the same dependency; verify with tests for both states of the setting
- [x] 1.5 While the setting is on, hand a push that carries a bulletin to the push service only for a device with a live session then, in the anonymous fan-out, the signed-in one and an operator's push recorded as a bulletin, queued pushes included; verify with tests that a signed-out device and a registered device whose session ran out each get a push with it off and none with it on
- [x] 1.6 Update the two route modules' descriptions, `docs/api-v4.md` and `server/AGENTS.md`, and say in `MIGRATE.md` how the setting is turned on and off; verify the full server suite passes on xs-mac

## 2. Backend release and deploy

- [x] 2.1 Bump to 4.12.0, release and deploy with the setting off; verify production answers a request without a session as before, and a request with a session and `courses` with only those courses (deployed 2026-12-09; the request with a session is verified with group 4's build, since the deploy check changed no data and signed nobody in)

## 3. iOS PR: ask signed in (tigerduck-app)

- [x] 3.1 Ask for course changes with the POST: the session, the academic calendar's current term and the well-formed course numbers, in that term, of the student's own class table and every imported class table; past 2000 list the student's own first and then class tables in list order; ask again when the term or the list changes and when a session arrives, never storing an answer under another account, term or list; do not ask signed out; verify with unit tests on the list and the request, and a test that an imported class table's course is listed
- [x] 3.2 Keep the stored feed, its version, its term and the list's hash per account, the demo account's own feed included, written with the `SignIn` the request was sent for, drop them in the sign-out plan, delete the old device-wide keys in a `Migrations/` entry and update `docs/account-state.md`; verify with a test that a second account starts without the first one's feed or ETag, a migration test and `check_account_state.py`
- [x] 3.3 Sign in to the backend again by itself when school credentials are readable and there is no session, with TigerSync on or off; verify with a unit test for TigerSync off, and that the prompt of `asksToSignInAgain` is unchanged
- [x] 3.4 Send the session on the bulletin routes and stop sending without one; show the signed-out state on the bulletins screens and for a bulletin notification opened signed out, reusing the app's signed-out component, and say bulletins could not be loaded while a signed-in student has no session; verify with unit tests and on-screen tests in light, dark and the largest text
- [x] 3.5 Give the owner the user-facing text of 3.4 as files for approval before pushing; verify the approved keys are in `app-translation`
- [x] 3.6 Run the touched suites and the whole phone target on xs-mac, the iOS 18 list in the VM, the macOS build, `check_comments.py`, `check_architecture.py`, `check_account_state.py`, `check_keys.py` and `check_macos_sources.py`

## 4. iOS release

- [ ] 4.1 Ship group 3 in iOS 4.2.0; verify on a released build that course changes show for the student's own and an imported class table with TigerSync on and off

## 5. Android (its maintainer)

- [ ] 5.1 Ask for course changes with the POST and send the session on the bulletin routes from the next minor release, and leave both out of the F-Droid flavour; verify with the maintainer's own checks and tell the iOS side the store date

## 6. Enforce (two weeks after groups 4 and 5 are in the stores, on the owner's word)

- [ ] 6.1 Raise the minimum app versions to the versions of groups 4 and 5, then turn `feeds_require_session` on; verify, six minutes later, that a request without a session gets 401 on all four GET routes, that the course change GET lists nothing to a session, `GET /calendar/semesters` still answers, and a signed-out device gets no bulletin push

## Workflow follow-up

- Archive the change after group 6: `openspec archive signed-in-feeds`.
