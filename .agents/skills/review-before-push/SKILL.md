---
name: review-before-push
description: Use before pushing a branch, every time, and when briefing a worker or starting a reviewer. Reviews the change for reuse across the whole project, every path into the state it touches, stored data, iOS 18/26/27 and CI, security, comments and docs, so review bots and CI find nothing new.
---

# Review before push

The bar: Greptile, Codex and CI find nothing this review could have found. A fix commit pushed
after review is a miss of this file. The same pull request closes it where it is cheapest to
enforce: a script or a test first, else a wider wording of a line already here, and a new line
only for a kind of mistake no line covers.

Work through the steps in order on the whole diff (`git diff origin/dev...HEAD`). Each step ends
with evidence: an `rg` result, a test name that fails on the old code, a run's result line.

## 1. Inventory

List every concept the diff introduces, one line each: a type, a function, a cache or store, a
parser or matcher, a comparison or ordering, a request with its caching, a UI pattern.

## 2. Reuse

For each line of the inventory, search the whole repository (`swift/`, `swift/Shared/`,
`swift/Packages/`, the tests, `tools/`) by name, by the API it calls and by its key literals.

- The project has one: use it.
- It has one that almost fits: extend it.
- It has several: extract one shared implementation, move every caller onto it, delete the rest.

A second implementation of something the project already does is a defect, as is a new copy
beside existing duplicates. A conditional GET with an ETag goes through `ConditionalGet`
(`BackendClient.revalidate` for the backend). Term ordering lives in `AcademicTerm`; host names
are normalized by `TLSPinMatcher.hostName`.

## 3. Every path into the state

For each state the diff writes, list every other way to reach it and give each one a test that
fails without the change:

- sign-out or an account switch while an `await` is pending
- a shared indicator or status the previous account left set, such as an error or a loading state
- the sync switch turned off or on mid-flight
- a retry and a duplicate submit
- a request that is asked again after it fails, such as one sent early with a fallback: the first
  try posts no stored password (`TokenSource.withoutRenewal`)
- a second cache of the same data (another language, a fallback)
- a background refresh, a relaunch, the Watch, widgets and macOS
- a return to the foreground: a refresh added to the first load runs there too
- a write that failed: it is sent again without waiting for the server's revision to move
- a per-period course change: a meeting whose changes cover only some of its periods, beside a
  cancellation of some of them
- another route that writes the same row, such as a form's save beside an approval or a batch:
  it takes the same guard
- a value read and then compared before a write, such as a stored switch before recording its
  change, or shared data counted before an action deletes it: read again under the lock the
  other writers take
- a resent message or push: it gets a new id wherever the client drops one it has seen
- a token that names a row deleted since, such as a device signed into another account: refused
  before anything is inserted under it
- a check that predicts what another component will do, such as a push check: it calls that
  component's own predicates, its skip checks and delays included

After every `await` that precedes a write, check `signIn.isCurrent` again before writing
(`docs/decisions/0029-account-bound-writes.md`). A late result for an old sign-in writes nothing.

## 4. Stored data and every caller

- A change in what stored data means or how it is shaped also reaches the copies already
  stored: `Defaults`, files, Keychain, caches still inside their freshness window, synced
  server rows. Test decoding a store the previous release wrote, and Keychain reads with the
  phone locked. One-time upgrade code goes in `swift/TigerDuck/Migrations/`.
- `rg` the old function, key, comparison or literal, and change every call site.
- A migration's statements run again after a rollback that kept the schema (`IF NOT EXISTS`,
  `OR REPLACE`, backfills that skip rows already done), and its `MIGRATE.md` rollback keeps it.
  What the older release writes meanwhile, such as edits and deletions, is recovered by the
  rerun or named in that rollback.

## 5. Platforms and CI

- Run the touched on-screen and UIKit-bridged suites on an iOS 26 simulator and an iOS 27 one
  before pushing. CI's phone job runs iOS 27.0 only; where iOS 26 or iOS 18 behavior is not
  run, say why in the pull request.
- CI runs nothing on iOS 18. `ios18-tests.txt` beside this file lists the suites and tests
  whose code behaves differently there: the calendar's VoiceOver
  page scroll, Settings search, the context menu, the location card, More's bar title and the search field a pull shows. A change to one of
  them or to that code runs the list on an iOS 18.6 simulator before pushing, and a suite joins
  the list once it has passed there. Xcode 27 downloads no runtime older than iOS 26, so that
  simulator takes Xcode 26 (`xcodebuild -downloadPlatform iOS -buildVersion 18.6`).
  iOS 18 differs in ways iOS 26 does not show: a change of a scroll view's `contentMargins`
  scrolls its content to offset zero there.
- A change to `swift/TigerDuckUITests/` builds that target before pushing (`raw build-for-testing`
  with remote-xcodebuild): unit test runs do not compile it, and CI runs no UI test.
- CI's `Xcode 26 build` job compiles with Xcode 26, which gives up type-checking a long
  expression mixing operators and conversions that Xcode 27 accepts: split such arithmetic into
  typed `let`s.
- Tests follow the `writing-tests` skill. A test that starts a scroll or an animation waits for
  the outcome it asserts, not for the motion to end.
- A new branch inside a service is tested through the service's own entry point, not only
  through the callback that calls it or the client below it.
- CI runs the on-screen tests (`on_screen_tests` in `.github/workflows/tests.yaml`) only when
  someone starts the Tests workflow by hand on the branch, so the author runs the touched ones
  before pushing: one at a time in the order of their names, after the suites that sort before
  them (`-parallel-testing-enabled NO`). A leftover such as an open menu fails a later suite only
  in that order, and a parallel run or the suite alone passes. Say in the pull request which
  on-screen suites ran; a reviewer who wants more runs `gh workflow run tests.yaml --ref <branch>`.
- A CI job, checker or script change is tried against its bypasses: a renamed or commented-out
  target, a non-ASCII path, a docs-only commit pushed after a code commit. A new macOS job uses
  the Xcode the phone job uses, checked against the runner image's README. A script resolves a
  path argument before handing it to another process, such as a simulator's test runner.
- No checker failure is "already on dev": run `tools/localization/check_keys.py` and the other
  `check_*.py` scripts on the branch, and fix what they report. A `LocalizedStringResource`
  property named like an argument label (`title`, `label`) makes `check_keys.py` read every
  literal passed with that label as a key; name it `titleKey`.
- Run the `check_*.py` scripts after `git add`: `check_macos_sources.py` reads tracked files only,
  so it passes while a new Swift file is still untracked.

## 6. Security

Required when the diff touches URLs, hosts, credentials, tokens, cookies, TLS, sign-in, files or
a parser of outside input:

- Normalize host names with `TLSPinMatcher.hostName` everywhere a host is compared.
- Choose an allowlist over a denylist.
- Feed each parser and loop empty, oversized and hostile input.
- An endpoint a client can call in a loop caps what one device stores per day, and free text
  it stores is capped wherever a list groups by it.
- A parser of something the platform also reads, such as a `data:` URL, accepts every form the
  platform accepts (percent-escapes, whitespace), or the two disagree on the same input.
- A time or date read from parts checks each part's range before combining them.
- Follow each credential: it reaches only the origin it belongs to.
- Then an adversarial reviewer, read-only, starting from the diff without the author's account.

## 7. Rules, comments, docs and UI

- The nearest `AGENTS.md` files, for example: upgrade code only in `Migrations/`; raw
  `UserDefaults` only through `AppUserDefaults`, DEBUG code included.
- A height measured from web content counts text that overflows a fixed-size box, and still
  shrinks when the content gets shorter.
- Comments: run `tools/run_python.sh tools/check_comments.py check --base origin/dev`, then reread each new
  comment. It keeps a reason the code cannot state. Delete a comment that repeats the code,
  tells the history, names an earlier build or cites a path a reader cannot open.
  List them all, tests included, with `git diff origin/dev...HEAD -U0 | grep -E '^\+\s*//'`;
  a test's doc comment that says what the test or its helper does goes too.
  A doc comment that restates its declaration's name, such as "What X throws" over
  `static var xWait` or "Whether ..." over a Bool key, goes too.
  A URL in a comment is Apple documentation, an RFC or a GitHub issue or pull request; the
  checker does not read hosts, so a forum or blog link passes it.
- `rg` the changed behavior's words in `openspec/`, `docs/` and `MIGRATE.md`, and update stale
  text.
- A doc, skill or comment names only files, tests, jobs and behavior that exist on the base
  branch or in this diff, never ones only another open branch has; check each with
  `git grep ... origin/dev` or the diff.
- UI: 375 pt wide, the largest Dynamic Type, dark mode, and the VoiceOver label and state of each
  new control.
- Portal web UI: render the changed component in headless Chromium at 1280 and 375 px with the
  most badges and the longest text a cell can hold, and measure that nothing is clipped.
- A page that replaces another keeps what the old one did, or the pull request says why not:
  its polling, its buttons and the routes they call, how it picks its term or filter.
- A link into a page behind a feature flag is behind the same flag.

## Done when

Every step has its evidence for this diff, and the reviewer's report has no Critical or High
finding. The pull request body says what was not run and why.
