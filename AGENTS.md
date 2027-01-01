# TigerDuck

Apple clients for TigerDuck, an NTUST campus assistant: the iOS app with a native macOS build,
the Apple Watch app, and widget and Live Activity extensions, all in `swift/`. `api-poc/` holds
Python probes for NTUST and Moodle endpoints. The push and sync backend is the separate
`tigerduck-app/tigerduck-backend` repository, reached at `https://api.tigerduck.app/v4/*`.

`swift/TigerDuck/`, `swift/TigerDuck/School/`, `swift/TigerDuck/Backend/`, `swift/TigerDuck/Mail/`,
`swift/TigerDuck/Migrations/`, `swift/TigerDuck/Devices/LiveActivity/` and `api-poc/api/` have their
own AGENTS.md. Read it before editing files in that directory.

## Agent files

- AGENTS.md files are the only rule files. Do not add a `CLAUDE.md`, `.claude/CLAUDE.md` or
  `CLAUDE.local.md`: with one present, Claude Code skips every AGENTS.md. Claude Code reads
  AGENTS.md from v2.1.277.
- Hand-written skills live in `.agents/skills/<name>/`, with a relative symlink to each in
  `.claude/skills/`. OpenSpec writes its own `openspec-*` copies into both folders.

## Setup

```bash
git submodule update --init --recursive      # before the first build
npm install -g @fission-ai/openspec@1.14.1   # the version the committed OpenSpec skills match
export OPENSPEC_TELEMETRY=0                  # put in your shell profile; opts out of usage statistics
brew install xcode-build-server
(cd swift && xcode-build-server config -project TigerDuck.xcodeproj -scheme TigerDuck)
```

The last line writes the gitignored `swift/buildServer.json`, without which `swift-lsp` reports
false errors. After upgrading OpenSpec, run `openspec update` and commit the regenerated skills
with the new version in the install line.

## Commands

```bash
xcodebuild test -project swift/TigerDuck.xcodeproj -scheme TigerDuck -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.3' -only-testing:TigerDuckTests
xcodebuild test -project swift/TigerDuck.xcodeproj -scheme 'TigerDuckWatch Watch App' -destination 'platform=watchOS Simulator,name=Apple Watch Series 12 (46mm),OS=27.3'
xcodebuild build -project swift/TigerDuck.xcodeproj -scheme TigerDuck -destination 'platform=macOS'
(cd swift/Packages/SwiftMail && swift test)
(cd swift/Packages/TigerDuckCore && swift test)
tools/check_all.sh                           # the repository checks and the tools' own tests
tools/run_python.sh tools/check_app_icon.py  # the primary icon against the portal's Default
```

`tools/run_python.sh tools/app_store_screenshots.py` takes the App Store screenshots from the demo
account in simulators (about 45 minutes). It runs only on a developer Mac: GitHub's runners never
finished it.

Run a script in `tools/` with `tools/run_python.sh`, which uses uv where it is installed and `python3`
otherwise. `tools/screen_check.py`, `tools/reduce_icon_layers.py` and, except for `--check`,
`tools/generate_app_icon_previews.py` need packages: run them with `uv run`.

Without `OS=`, xcodebuild picks the newest installed runtime, which may not have that device
(`xcrun simctl list devices available`). Run one `xcodebuild` at a time; two at once compete for
the same build folder.

## Conventions

- Reuse before writing: search the whole repository for an implementation of each concept a
  change needs, and use, extend or extract it into one shared place for every caller. Before
  every push, follow the `review-before-push` skill.
- A fix made before a branch's first push goes into the commit it corrects
  (`git commit --fixup=<sha>`, then `git rebase --autosquash --gpg-sign origin/dev`), so a pull
  request opens without commits that fix its own earlier ones. `git diff ORIG_HEAD HEAD` is empty
  when the fold kept the tested tree. A fix made after the push is a new commit: rewriting a
  pushed branch moves review comments off their lines.
- One-time upgrade compatibility code goes only in `swift/TigerDuck/Migrations/`.
- Label issues and pull requests as `docs/issue-triage.md` says.
- Localized strings come from the `app-translation` submodule, which takes its own pull requests.
  Each Apple target's build generates its `.lproj` bundles, so `swift/` holds no `*.lproj` folder
  or `.strings` file. Two exceptions hold zh-Hant and English only: What's New feature pages,
  whose copy is written in Swift in `swift/TigerDuck/Features/Updates/` (`WhatsNewCatalog.swift`
  and its page files), and Siri's phrases, which Apple's build tools read from
  `swift/TigerDuck/AppShortcuts.xcstrings`.
- A function, property or table that hands out a localization key returns or holds a
  `LocalizedStringResource`; `tools/localization/check_keys.py` does not read a key held in a
  plain `String`.
- The app and Watch app targets, unlike the others, default to `@MainActor`
  (`SWIFT_DEFAULT_ACTOR_ISOLATION`). Mark a type used off the main actor there `nonisolated`, or
  its synthesized conformances are main-actor isolated.
- App icons are Icon Composer documents. One in `swift/AppIcons/`, a synchronized folder, ships as
  it is, in glass, and adds 1 to 5 MB to the app; one in `swift/AppIconSources/` ships as a flat
  picture of its layers, `swift/AppIcons/Flat.xcassets/<name>.appiconset`, at about 0.1 MB. New
  icons are flat unless the owner wants the glass. The build ships
  `ASSETCATALOG_COMPILER_APPICON_NAME`'s as the primary and every other one as an alternate.
- An icon's PascalCase name is its asset name and the alternate icon name devices store, so a
  released one is never renamed; its layer images are snake_case with a two-digit back-to-front
  index (`00_tiger_suit.svg`). Layers are SVG without filters, text as outlines; in a glass icon,
  one SVG cannot draw is a PNG, reduced with `uv run tools/reduce_icon_layers.py`. Art that reaches
  the edge goes on past the 1024-point canvas, as the Watch's circle shows more: a flat icon's
  layers all have the view box `-80 -80 1184 1184`. A new icon also takes an `AppIcon` case, an
  `app_icon_name_*` key and then `uv run tools/generate_app_icon_previews.py`. Then tell the
  backend: `scripts/render_app_icons.py` there draws it for the portal and websites, and register
  takes at most 128 names.
- The primary icon, the one the App Store shows, is the icon the portal's iOS icon order makes
  Default: its first one the build ships. A release bump runs
  `tools/run_python.sh tools/check_app_icon.py --write`, which sets
  `ASSETCATALOG_COMPILER_APPICON_NAME` to it, and the check fails a pull request to `main` that
  differs.
- After adding, moving or deleting an app-target Swift file, run
  `tools/run_python.sh tools/check_macos_sources.py --write`, listing the file in
  `tools/macos-excluded-sources.txt` first if macOS must not compile it. The script owns the
  `INCLUDED_SOURCE_FILE_NAMES[sdk=macosx*]` arrays in `project.pbxproj`.

## Comments

`tools/check_comments.py` checks the language, citations, length and plain wording (no em dashes,
bold, labels or emphasis words) of Swift comments in CI and, in Claude Code, after every edit
(`.claude/hooks/check-comments.sh`). Review applies the rest:

- Comment only what the code cannot say: a behavior of Apple's platforms, the school's servers,
  a dependency or a protocol we cannot change, a contract callers rely on, a license, or an
  issue or RFC link. Write the reason; git keeps the history and who decided.
- When our own code needs a comment to be understood, such as its ordering, a flag or a guard,
  add the missing name, type or state instead.
- Cite only what a reader can open: repository paths, RFC sections, Apple documentation, issue
  and pull request URLs.
- Longer knowledge goes where it belongs: rationale that spans files in an ADR under
  `docs/decisions/`, procedures in a skill, agent rules in the nearest AGENTS.md, and described
  behavior in a test.

## Planning

- Use an OpenSpec change (the `openspec-propose` skill, `/opsx:propose` in Claude Code) only for
  work that spans sessions, changes the architecture or needs both maintainers to agree. Plan
  smaller work in plan mode or with `/feature-dev`.
- Archive a change with `openspec archive <name>` after its last pull request merges.
- Write plans and specs only to tracked paths.

## Gotchas

- The Watch complication target, `TigerDuckWatchWidgetExtension`, compiles only the files of
  `swift/Shared/`, the Watch app and the app folder that its membership exceptions in
  `project.pbxproj` list, so a file they come to need joins that list. The Watch app also
  compiles the complication's entry, provider and views, for `TigerDuckWatch Watch AppTests`.
- `swift/Packages/SwiftMail/`, `swift/Packages/libarchive/` and `swift/Packages/xz/` are vendored;
  read the package's `VENDORED.md` before changing it.
