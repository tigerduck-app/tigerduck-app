# Tasks

## 1. Backend PR: pairing (tigerduck-backend)

- [ ] 1.1 Add `pen_pal_pairings` and `pen_pal_codes` with an Alembic migration that runs twice safely and indexes both student columns, delete a student's rows with their account, and purge dead codes through `RETENTION_PURGES`; verify with a migration test, a test that deregistering a student removes their pairings and a test of the purge
- [ ] 1.2 Add `POST /v4/pen-pals/codes` (a 130-bit code stored as a hash, 10 minutes, replacing the caller's earlier code, 409 `sync_off` and `pen_pal_limit`) and `DELETE /v4/pen-pals/codes/{code}`; verify with tests for each case
- [ ] 1.3 Add `GET /v4/pen-pals/codes/{code}` (to a holder the asker's name and ID; to the asker the state and who asks), `POST …/ask` and `POST …/accept`, under a lock on the code and both students: 404 `code_not_found` for taken-back, expired and unknown codes alike, 409 `own_code`, `already_pen_pals`, `sync_off`, `pen_pal_unavailable`, `pen_pal_limit`, one request per code, the same answer to a retry, reads and asks limited together to 10 a minute with the limiter the sign-in routes use; verify with tests for each case, for two students asking at once, for a refusal and for a retry of each call
- [ ] 1.4 Add `GET /v4/pen-pals` (without versions yet), `PATCH /v4/pen-pals/{id}` for the caller's own switches only, and `DELETE /v4/pen-pals/{id}`; ending also takes the pairing out of both students' `pen_pals` documents, a retried ending answers as the first, and a `PUT` of that document drops pairings that are not the writer's; verify with tests that a third student gets 404 on another pairing's ID, that ending removes the row and the documents' entries, and that an offline device's later write cannot restore them
- [ ] 1.5 Document the routes in `docs/api-v4.md` and the rules in `server/AGENTS.md`; verify the full server suite passes on xs-mac

## 2. Backend PR: what a pen pal reads (tigerduck-backend)

- [ ] 2.1 Add `GET /v4/pen-pals/{id}/class-table`: every term's course numbers and colours from enrolled and hand-added courses that have a course number, and `GET /v4/pen-pals/{id}/clubs` from the owner's `club_subscriptions` document, passing only well-formed course numbers, colours and club IDs; 403 `class_table_frozen` and `not_allowed`, 409 `paused` (no live device of either student with TigerSync and course sync both on, or an account not active, whatever rows are held), an ETag each, the pairing, switches and data read in one transaction's view; verify with tests for a dropped course, a hidden one, one without a number, a custom name never sent, a course number that is not one, clubs off, clubs on while frozen, paused with course sync off everywhere while courses are still held, and not paused with one of two devices still on, and an ending between the check and the data
- [ ] 2.2 Add `GET /v4/pen-pals/{id}/assignments` with a response model of exactly the fields of the design's D7, the description reduced to text, only rows the backend's own Moodle read wrote and with that read's text, an empty list unless a device of the owner syncs assignments, no assignment of an ignored course, none ignored or archived by itself, none of a course not on the shared class table, 403 `not_allowed`, an ETag; verify with tests that fail if the grade, note, link or an image reaches the response, if a title only the app uploaded does, or if rows kept for reminders do
- [ ] 2.3 Add `paused`, the three `versions` and the list's ETag to `GET /v4/pen-pals`; verify with tests that a version changes exactly when the matching route's response does, and measure a list read with 50 pen pals
- [ ] 2.4 Add the `pen_pals` settings namespace with its migration, as `club_subscriptions` was added and before the migration of `synced-preferences`; verify with the settings and initial-upload tests
- [ ] 2.5 Update `docs/api-v4.md` and `server/AGENTS.md`; verify the full server suite passes on xs-mac

## 3. Backend PR: the portal (tigerduck-backend)

- [ ] 3.1 Add an operator route that lists a student's pen pals and ends one pairing with a reason, written to the audit log; verify with tests for the list, the ending and the audit row
- [ ] 3.2 Show the list and the ending on the portal's student page, without switches or nicknames, and return the `pen_pals` settings document without its contents from the sync inspection; verify with the portal's tests and its checks, one of which fails if a nickname reaches an operator

## 4. Backend release and deploy

- [ ] 4.1 Bump the minor version, release and deploy with backup; verify on production that two test students pair, read each other's class table and end the pairing
- [ ] 4.2 Send the Android maintainer's agent the routes, the error codes and the `pen_pals` document's JSON; verify the message is sent

## 5. Share page PR (tigerduck-app/web-share)

- [ ] 5.1 Give the `PENPAL` type a page that says what the link is and shows no code, and add its path to the associated domains file; verify the link opens the app on a device and the page in a browser

## 6. Mock (before any iOS screen is built)

- [ ] 6.1 Publish an artifact mock of the class table list (both kinds, the imported mark, the nickname button, the paused and frozen marks), the pen pal's switches, the pairing code screen, the two confirmations and the nickname step, an assignment's description, and the question before turning TigerSync off, at phone width in light and dark; verify the owner approves it

## 7. iOS PR: data (tigerduck-app)

- [ ] 7.1 Add the pen pal API client and types, and let the class table list's store hold a pen pal beside an imported class table without changing the stored imports; verify with unit tests that a file written by 4.1.2 loads unchanged
- [ ] 7.2 Add the list refresh: bound to the `SignIn` it was started for, only while TigerSync is on on the device, one conditional read on launch, return and pull to refresh, then every class table and assignment list whose version differs from the one last applied; discard an answer for a pairing no longer listed or for another account; delete a pen pal the list no longer holds, switch a class table screen showing them back to the student's own and write the widgets and the Watch again; drop clubs and assignments a pen pal stopped allowing; keep the class table last read when the backend answers frozen or paused; verify with unit tests for 304, one changed version, a failed read retried after a 304, an ended pairing while shown and in a widget, a withdrawn switch, frozen and paused
- [ ] 7.3 Draw a pen pal's terms through the lookup and `ShownPersonModel` an imported class table uses, with the owner's colours, and add its current-term courses to the course change list of `signed-in-feeds`; verify with unit tests and that the widgets' snapshot carries a pen pal
- [ ] 7.4 Add the `pen_pals` settings document, with nickname, section, the pen pals' order and the own nickname; delete it and every pen pal's data in the sign-out plan; move the value-by-value merge and the one-run-at-a-time syncer out of the club subscriptions' types into one shared place both documents use, not a second copy; verify the club subscriptions' tests pass unchanged, with document, merge and sync tests for `pen_pals` and a test that order merges around imported class tables
- [ ] 7.5 Add the new files and keys to `docs/account-state.md`; run the touched suites and the whole phone target on xs-mac, the macOS build, `check_comments.py`, `check_architecture.py`, `check_account_state.py` and `check_macos_sources.py`

## 8. iOS PR: screens (tigerduck-app, after 6.1 is approved)

- [ ] 8.1 Add the pairing code screen (QR, link to send, a new code when it expires, the 2-second read while it shows, the code taken back on leaving), the confirmation on both sides before pairing (who a scanned code or an opened `PENPAL` link is from; who asks), the answer to the student who asked when the other refuses or left, a link opened signed out kept as a share link is, the demo account and the Mac saying pairing is not available, and the confirmation with name, student ID and nickname; replace an imported class table of the same student keeping its nickname, place and section; verify with unit tests and on-screen tests
- [ ] 8.2 Rebuild the class table list as approved: one order for both kinds, the imported mark, the nickname button on every row with the name-and-ID placeholder, a tap on a pen pal opening its three switches and ending the pairing; verify with on-screen tests in light, dark and the largest text, and VoiceOver actions for each
- [ ] 8.3 Show the owner's clubs on a shared class table, and their assignments that are not done in the course sheet with the grid's mark, feeding the existing rows and mark, with the description shown on a tap; verify with unit tests and on-screen tests for allowed, not allowed and done
- [ ] 8.4 Show frozen with its date and paused, list pen pals as paused while the student's own TigerSync is off, ask before turning TigerSync off while there are pen pals and turn it off only once the backend confirmed; verify with on-screen tests and a unit test that the switch stays on when the backend cannot be reached
- [ ] 8.5 Show shared class tables on the Mac without pairing or switches, and give the demo account its made-up pen pal and a code that pairs nobody, opening an Android issue for the same entry in the shared `demo.json`; verify with the macOS build, a demo account test offline and the App Store screenshot script's class table shots
- [ ] 8.6 Give the owner every new user-facing string as files for approval before pushing, and add the What's New page; verify the approved keys are in `app-translation` and `check_keys.py` passes
- [ ] 8.7 Run the touched on-screen suites one at a time, the whole phone target, the iOS 18 list in the VM, the macOS build and the repository's checks on xs-mac

## 9. iOS release

- [ ] 9.1 Ship groups 7 and 8 in the next minor release; verify on released builds that two students pair by QR and by link, each sees the other's class table follow a dropped course, and ending removes it for both

## 10. Android (its maintainer)

- [ ] 10.1 Implement the same routes and the `pen_pals` document on `feat/friends` when scheduled; verify an iOS student and an Android student pair and read each other's class table

## Workflow follow-up

- Archive the change after group 9: `openspec archive pen-pals`. Group 10 is tracked in the Android repository.
