# Tasks

## 1. Backend PR: pairing (tigerduck-backend)

- [ ] 1.1 Add `pen_pal_pairings` and `pen_pal_codes` and the `pen_pals` settings namespace (as `club_subscriptions` was added) with an Alembic migration that runs twice safely and indexes both student columns, delete a student's rows with their account, and purge dead codes through `RETENTION_PURGES`; verify with a migration test, a test that deregistering a student removes their pairings and a test of the purge
- [ ] 1.2 Add `POST /v4/pen-pals/codes` (a 130-bit code stored as a hash with an ID of its own, 10 minutes, replacing the caller's earlier code, 409 `sync_off` and `pen_pal_limit`), and for its asker `GET`, `POST …/accept` and `DELETE /v4/pen-pals/codes/{id}`; verify with tests for each case
- [ ] 1.3 Add `POST /v4/pen-pals/codes/look` and `POST /v4/pen-pals/codes/ask`, the code in the body, under a lock on the code and both students: 404 `code_not_found` for taken-back, expired and unknown codes alike except `refused` to the student who had asked, 409 `own_code`, `already_pen_pals`, `sync_off`, `pen_pal_unavailable`, `pen_pal_limit`, one request per code, the same answer to a retry, looks and asks limited together to 10 a minute with the limiter the sign-in routes use and a student's reads of their own code and request outside it; add `POST /v4/pen-pals/codes/withdraw`, let a request lapse 10 seconds after its student's last read, answer an accept of a gone request 409 `request_gone`, tell the student who asked `refused` for every ending that is not a pairing, and take the two students' locks in the order of their IDs; verify with tests for each case, for two students asking at once, for crossed requests on each other's codes, for a refusal, a withdrawal, a lapse, a second code and a limit reached before the accept, for a minute of 2-second reads by both sides, for a retry of each call, and that no route takes the code in its address
- [ ] 1.4 Add `GET /v4/pen-pals` (without versions yet), `PATCH /v4/pen-pals/{id}` for the caller's own switches only, and `DELETE /v4/pen-pals/{id}`; one function ends a pairing for a student, an operator and an account's deletion alike (the portal's deregistration and the replay after a restore included), takes it out of both students' `pen_pals` documents and leaves the line a restore replays, a retried ending answers as the first, and the `PUT` and the first upload of that document drop pairings that are not the writer's; verify with tests that a third student gets 404 on another pairing's ID, that each ending, the portal's deregistration among them, removes the row and both documents' entries, that a restore replays an ending, and that an offline device's later write or first upload cannot restore them
- [ ] 1.5 Document the routes in `docs/api-v4.md` and the rules in `server/AGENTS.md`; verify the full server suite passes on xs-mac

## 2. Backend PR: what a pen pal reads (tigerduck-backend)

- [ ] 2.1 Add `GET /v4/pen-pals/{id}/class-table`: every term's course numbers and colours from enrolled and hand-added courses that have a course number and no tombstone, in terms the academic calendar lists, and `GET /v4/pen-pals/{id}/clubs` from the owner's `club_subscriptions` document, passing only well-formed course numbers, colours and club IDs; 409 `paused` (no undeleted device of either student with TigerSync and course sync both on, or an account not active, whatever rows are held) before 403 `class_table_frozen` and `not_allowed`, an ETag each compared only after those checks, the pairing, switches and data read in one transaction's view; verify with tests for a dropped course, a hidden one, one without a number, a hidden course uploaded again beside its tombstone, a custom name never sent, a course number and a term that are not one, clubs off, clubs on while frozen, paused with course sync off everywhere while courses are still held, not paused with one of two devices still on, an old ETag after freezing, and an ending between the check and the data
- [ ] 2.2 Record on an assignment's row when the backend's own Moodle read last wrote its text, with a migration that leaves existing rows unmarked; add `GET /v4/pen-pals/{id}/assignments` with a response model of exactly the fields of the design's D7, Moodle's assignment ID as `id`, the description reduced to text, only rows so marked and with that read's text, an empty list unless a device of the owner syncs assignments, no assignment of an ignored course, none ignored or archived by itself, none of a course not on the shared class table, 403 `not_allowed`, 403 `class_table_frozen` while the live class table is off, an ETag; verify with tests that fail if the grade, note, link or an image reaches the response, if a title only the app uploaded does, or if rows kept for reminders do
- [ ] 2.3 Add `paused`, the three `versions` and the list's ETag to `GET /v4/pen-pals`; verify with tests that a version changes exactly when the matching route's response does, and measure a list read with 50 pen pals
- [ ] 2.4 Update `docs/api-v4.md` and `server/AGENTS.md`; verify the full server suite passes on xs-mac

## 3. Backend PR: the portal (tigerduck-backend)

- [ ] 3.1 Add an operator route on the backend's operator listener that lists a student's pen pals and ends one pairing through the shared ending function, with a reason written to the audit log; verify with tests for the list, the ending and the audit row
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
- [ ] 7.2 Add the list refresh: after the course change list of `signed-in-feeds` 3.1 is merged, bound to the `SignIn` it was started for, only while TigerSync is on on the device, one conditional read on launch, return and pull to refresh, then every class table, club list and assignment list whose version differs from the one last applied; apply an answer only if the newest list still holds that pen pal, still shows them allowing it and carries that version; delete a pen pal the list no longer holds, switch a class table screen showing them back to the student's own and write the widgets and the Watch again; drop clubs and assignments a pen pal stopped allowing; keep the class table last read when the backend answers frozen or paused; verify with unit tests for 304, one changed version, a failed read retried after a 304, an answer arriving after its switch was turned off, a new club, an ended pairing while shown and in a widget, a withdrawn switch, frozen and paused
- [ ] 7.3 Draw a pen pal's terms through the lookup and `ShownPersonModel` an imported class table uses, with the owner's colours, and add its current-term courses to the course change list of `signed-in-feeds`; verify with unit tests and that the widgets' snapshot carries a pen pal
- [ ] 7.4 Add the `pen_pals` settings document, with nickname, section, the pen pals' order and the own nickname; delete it and every pen pal's data in the sign-out plan; move the value-by-value merge and the one-run-at-a-time syncer out of the club subscriptions' types into one shared place both documents use, not a second copy; verify the club subscriptions' tests pass unchanged, with document, merge and sync tests for `pen_pals` and a test that order merges around imported class tables
- [ ] 7.5 Add the new files and keys to `docs/account-state.md`; run the touched suites and the whole phone target on xs-mac, the macOS build, `check_comments.py`, `check_architecture.py`, `check_account_state.py` and `check_macos_sources.py`

## 8. iOS PR: screens (tigerduck-app, after 6.1 is approved)

- [ ] 8.1 Add the pairing code screen (QR, link to send, a new code when it expires, the 2-second read while it shows, the code taken back on leaving), the confirmation on both sides before pairing (who a scanned code or an opened `PENPAL` link is from; who asks), the answer to the student who asked when the other refuses or left, the request withdrawn when that student leaves the waiting screen, the code kept while the app is in the background and taken back when its screen is closed, a link opened signed out kept as a share link is, the demo account and the Mac saying pairing is not available, and the nickname step that follows the two confirmations, with name and student ID; replace an imported class table of the same student keeping its nickname, place and section; verify with unit tests and on-screen tests
- [ ] 8.2 Rebuild the class table list as approved: one order for both kinds, the imported mark, the nickname button on every row with the name-and-ID placeholder, a tap on a pen pal opening its three switches and ending the pairing; verify with on-screen tests in light, dark and the largest text, and VoiceOver actions for each
- [ ] 8.3 Show the owner's clubs on a shared class table, and their assignments that are not done in the course sheet with the grid's mark, feeding the existing rows and mark, with the description shown on a tap; verify with unit tests and on-screen tests for allowed, not allowed and done
- [ ] 8.4 Show frozen with its date and paused, list pen pals as paused while the student's own TigerSync is off, ask before turning TigerSync or course sync off while there are pen pals and turn either off only once the backend confirmed; verify with on-screen tests and unit tests that each switch stays on when the backend cannot be reached
- [ ] 8.5 Show shared class tables on the Mac without pairing or switches, and give the demo account its made-up pen pal and a code that pairs nobody, opening an Android issue for the same entry in the shared `demo.json`; verify with the macOS build, a demo account test offline and the App Store screenshot script's class table shots
- [ ] 8.6 Give the owner every new user-facing string as files for approval before pushing, and add the What's New page; verify the approved keys are in `app-translation` and `check_keys.py` passes
- [ ] 8.7 Run the touched on-screen suites one at a time, the whole phone target, the iOS 18 list in the VM, the macOS build and the repository's checks on xs-mac

## 9. iOS release

- [ ] 9.1 Ship groups 7 and 8 in the next minor release; verify on released builds that two students pair by QR and by link, each sees the other's class table follow a dropped course, and ending removes it for both

## 10. Android (its maintainer)

- [ ] 10.1 Implement the same routes and the `pen_pals` document on `feat/friends` when scheduled; verify an iOS student and an Android student pair and read each other's class table

## Workflow follow-up

- Archive the change after group 9: `openspec archive pen-pals`. Group 10 is tracked in the Android repository.
