# Tasks

## 1. Backend PR: the `course_skips` namespace (tigerduck-backend)

- [ ] 1.1 Add `course_skips` to the settings namespaces with its migration, after the `pen_pals` one, as `club_subscriptions` was added; verify with the migration, settings and initial-upload tests and the full server suite on xs-mac
- [ ] 1.2 Release and deploy with the next backend release; verify `PUT` and `GET /v4/settings/course_skips` on production

## 2. iOS PR: ignored club activities and skipped days (tigerduck-app, after the pen pal data PR)

- [ ] 2.1 Add `ignored` to the club subscriptions document, written and read by the store behind `ignoredClubActivities`, an entry for stopping an ignore, the map written whole with entries whose day has passed in Taipei left out; verify with document and merge tests, a test that stopping on one device wins over an older ignore on another, a test that a passed day leaves the stored document, and a test that an older document without the key loads
- [ ] 2.2 Add the `course_skips` document on the shared merge and syncer, read and written by the course record's skipped dates, restoring a day as a timed entry, dropping entries of ended terms; verify with document, merge and sync tests and a test that widgets and the Live Activity leave out a day skipped on another device
- [ ] 2.3 Wire both into the full sync, the change feed and the sign-out plan as club subscriptions are; verify with the full sync's tests
- [ ] 2.4 Run the touched suites and the whole phone target on xs-mac, the macOS build and the repository's checks

## 3. iOS PR: display settings and layouts (tigerduck-app)

- [ ] 3.1 Move the five display settings and the two layouts to per-account keys written with the `SignIn`, with a `Migrations/` entry that gives the device's values to the signed-in student and rows in `docs/account-state.md`; verify with a migration test, a test that a second account does not get the first one's values and `check_account_state.py`
- [ ] 3.2 Add the `schedule_display` document for the five settings, a value from before the update written with the earliest time when it differs from the default and not at all otherwise; verify with tests for two settings changed apart, for the first sync of two devices and for an old choice that must not replace a newer one
- [ ] 3.3 Add the `home_layout` document for the sections and the tabs, each list replaced whole, unknown entries kept, the Mac's own tabs left alone; verify with tests for a newer app's section and for the Mac
- [ ] 3.4 Wire both into the full sync, the change feed and the sign-out plan; verify with the full sync's tests
- [ ] 3.5 Tell the Android maintainer's agent the four documents' shapes; verify the message is sent with the JSON of each
- [ ] 3.6 Run the touched suites and the whole phone target on xs-mac, the macOS build and the repository's checks

## 4. iOS release

- [ ] 4.1 Ship groups 2 and 3; verify on two released devices of one account that each of the four kinds changed on one appears on the other

## Workflow follow-up

- Archive the change after group 4: `openspec archive synced-preferences`.
