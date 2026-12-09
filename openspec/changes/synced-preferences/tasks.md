# Tasks

## 1. iOS PR: ignored club activities (tigerduck-app, after the pen pal data PR)

- [x] 1.1 Add `ignored` to the club subscriptions document, written and read by the store behind `ignoredClubActivities`, an entry for stopping an ignore, entries whose day passed in Taipei more than a day ago taken out of the stored document by the next write that carries a change and never written out alone; verify with document and merge tests, a test that stopping on one device wins over an older ignore on another, a test that a passed day leaves the stored document with a change and not alone, a test that two devices three days apart do not write an ignore in and out, and a test that an older document without the key loads
- [x] 1.2 Run the touched suites and the whole phone target on xs-mac, the macOS build and the repository's checks

## 2. iOS PR: display settings and layouts (tigerduck-app)

- [x] 2.1 Move the five display settings and the two layouts into the account's documents as the device holds them, under per-account keys written with the `SignIn`, with a `Migrations/` entry that gives the device's values to the signed-in student, or drops them when nobody is signed in, and rows in `docs/account-state.md`; verify with a migration test for each case, a test that a second account does not get the first one's values and `check_account_state.py`
- [x] 2.2 Add the `schedule_display` document for the five settings, a value from before the update written with the earliest time when it differs from the default and not at all otherwise; verify with tests for two settings changed apart, for the first sync of two devices and for an old choice that must not replace a newer one
- [x] 2.3 Add the `home_layout` document for the layout and the tabs, each whole with its time and format number, a device that reads a newer format keeping its own and writing none, the Mac's own tabs left alone; verify with tests for a reorder, for a newer format and for the Mac
- [x] 2.4 Wire both into the full sync, the change feed and the sign-out warning, kept through a sign-out for the same student's return and cleared at anyone else's sign-in, sending and reading neither while TigerSync is off; verify with the full sync's tests and a test that nothing is sent with TigerSync off
- [x] 2.5 Tell the Android maintainer's agent the three documents' shapes; verify the message is sent with the JSON of each
- [x] 2.6 Run the touched suites and the whole phone target on xs-mac, the macOS build and the repository's checks

## 3. iOS release

- [ ] 3.1 Ship groups 1 and 2; verify on two released devices of one account that each of the three kinds changed on one appears on the other

## Workflow follow-up

- Archive the change after group 3: `openspec archive synced-preferences`.
