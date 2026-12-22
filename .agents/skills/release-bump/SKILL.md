---
name: release-bump
description: Use when bumping TigerDuck's marketing version (vX.Y.Z) or only its build number, or preparing a dev → main release pull request — runs the local review every bump waits for, bumps project.pbxproj (marketing version and build number), adds the in-app whatsnew.json entry, refreshes the README.md + README.en.md version badge, creates a single chore(release) commit, and after the tag publishes the bilingual GitHub release. Trigger on phrases like "bump version", "bump the build number", "升版", "release X.Y.Z", "發 release", or whenever pbxproj's MARKETING_VERSION or CURRENT_PROJECT_VERSION changes are staged.
---

# TigerDuck Release Bump

End-to-end checklist for cutting a new TigerDuck App Store release. The whole loop should be one commit. Optimized for fast iteration — minimal questions, surgical edits.

## When to invoke

- User says "bump version to X.Y.Z" / "升版到 X.Y.Z" / "release X.Y.Z"
- User says "新版本送出" / "版本送出了" and asks to update README
- A diff already stages `swift/TigerDuck.xcodeproj/project.pbxproj` with a `MARKETING_VERSION` or `CURRENT_PROJECT_VERSION` change
- User asks for a build-number-only bump, or a `dev` → `main` pull request needs one
- User says "幫我 commit" and the diff is exactly a version bump

## Inputs

Gather from the user only if not already obvious:

1. **Target version** `X.Y.Z` — auto-detect if pbxproj is already staged (read the `+` lines).
   It is one SemVer step above `origin/main`: patch + 1, minor + 1 with patch 0, or a higher
   major with the rest 0 (the major follows the backend API's). Kept unchanged, the build number
   rises by exactly 1 instead. `version-bumped.yaml` fails a `dev` → `main` pull request otherwise.
2. **Highlights** for `whatsnew.json` and the GitHub release — auto-extract from `git log <prev-tag>..HEAD` if the user hasn't dictated them
3. **Build number** — current `CURRENT_PROJECT_VERSION` + 1, unless the user names one

## Procedure

### 1. Audit current state

```bash
git status
git tag --sort=-creatordate | head -3                           # latest 3 tags
# Commits since the last release bump. Not `git describe`: the tags sit on
# main's merge commits, which dev often doesn't contain, so it finds an older one.
git log --oneline "$(git log -1 --format=%h --grep='^chore(release): bump marketing version')"..HEAD
grep -oE '(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = [^;]*;' swift/TigerDuck.xcodeproj/project.pbxproj | sort | uniq -c
git show origin/main:swift/TigerDuck.xcodeproj/project.pbxproj | grep -oE '(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = [^;]*;' | sort | uniq -c
```

The pbxproj has **18** `MARKETING_VERSION` lines: **10 are real shipping
targets** (Debug + Release each for TigerDuck, TigerDuckLiveActivity,
`watchkitapp`, Widgets and the Watch complication) and **8 are `= 1.0;`
placeholders** (the four test / UITest targets). **Only bump the 10 shipping
lines** — leave `1.0` alone.

Confirm the split with the `uniq -c` output rather than trusting this count;
targets get added.

Every shipping line must move together. Apple rejects a build whose embedded
extensions or watch app disagree with the host app on `CFBundleShortVersionString`.

`CURRENT_PROJECT_VERSION` (the build number) is a **separate 18-line set** with
no placeholders: all 18, test targets included, always move together.

### 1a. Review the release locally until nothing High is left

Every bump, a patch or a build-number-only one too, waits for a local code review of everything
the release ships, `git diff origin/main...origin/dev`, and the bump commit comes only once a
review finds nothing of High severity or above. High is what a reviewer may call Important: a
real user-facing bug, data loss, a privacy or security problem, or a likely crash.

- Split a large diff by area into slices of about 5k changed lines (core and services, Moodle,
  class table and extensions, mail, the rest) and review one slice at a time.
- One reviewer agent per round, read-only, whose prompt says to work alone and start no other
  agents. It reports Critical / High / Minor findings, each with file:line, a concrete failure
  scenario and its confidence, and skips what an open issue already tracks.
- Fix each Critical and High finding in its own pull request to `dev`, with a test that fails
  without the fix. A fix that touches security, data loss, an account switch or a migration is
  reviewed again; repeat until that review finds nothing High or above.
- A Minor finding becomes an issue only when a user could notice it, it risks data or security, or
  it takes over an hour. Fix the rest in place or drop them. None of them holds the release.
- The release pull request lists the review's fixes and closes their issues.

### 2. Bump pbxproj — marketing version *and* build number (skip if already staged)

**Every marketing bump also increments the build number by 1.** The repo's
`CURRENT_PROJECT_VERSION` is kept equal to the build number Xcode Cloud shows
for the release, so a local build and the CI build report the same
`CFBundleVersion`. If the user names a different number (Xcode Cloud ran extra
builds since), use theirs.

```bash
sed -i '' -e 's|MARKETING_VERSION = <PREV>;|MARKETING_VERSION = <NEW>;|g' \
          -e 's|CURRENT_PROJECT_VERSION = <PREV_BUILD>;|CURRENT_PROJECT_VERSION = <NEW_BUILD>;|g' \
          swift/TigerDuck.xcodeproj/project.pbxproj
```

The `= 1.0;` placeholders are untouched because they don't match `<PREV>`.
Re-run the `uniq -c` grep: **10** × `<NEW>` and **18** × `<NEW_BUILD>`.

Then `tools/run_python.sh tools/check_app_icon.py --write`: it sets `ASSETCATALOG_COMPILER_APPICON_NAME` to
the icon the portal's iOS order makes Default today, so the App Store shows what Default shows in
the app. A change goes into the bump commit as one more pbxproj bullet.

If `origin/main` (from the audit) is already on `<NEW_BUILD>` or higher — a
hotfix shipped from `main` — go above it; App Store Connect rejects a reused
build number.

### 3. Synthesize highlights

Read `git log <prev-tag>..HEAD --oneline` and group commits. Pick the user/product-meaningful items, **skip pure refactors and internal cleanups**. They feed `whatsnew.json` (step 5) and the GitHub release (step 7). The READMEs carry no version history or roadmap: releases live on GitHub Releases and plans on GitHub Milestones.

### 4. Update the version badge in README.md + README.en.md

Both files always change together, one edit each (around line 9):

```text
old: [![Version](https://img.shields.io/badge/Version-v<PREV>-00BB00?style=for-the-badge)](https://github.com/tigerduck-app/tigerduck-app/releases/tag/v<PREV>)
new: [![Version](https://img.shields.io/badge/Version-v<NEW>-00BB00?style=for-the-badge)](https://github.com/tigerduck-app/tigerduck-app/releases/tag/v<NEW>)
```

Color is **`00BB00`**. Do not change. The link target is the GitHub release step 7 publishes.

### 5. Add the in-app "What's new" entry

`swift/TigerDuck/whatsnew.json` holds each version's **summary**. On first
launch after an update the sheet shows every version since the last one shown,
oldest first, each as its `WhatsNewCatalog` pages followed by its summary; the
Settings → About "What's new" replay shows the newest version alone.
**A version with no entry here shows no summary**, and an upgrade that brings
neither an entry nor a catalog page shows no sheet at all.
The decoder is defensive, so a missing entry is not an error you will see in the
app. Add it every marketing bump, fix-only releases included, in the bump
commit, so the entry is on `dev` before the release PR merges to `main` and the
merge commit is tagged.

CI catches a missing entry only on that PR:
`.github/workflows/whatsnew-has-version.yaml` fails a `dev` → `main` pull
request whose `MARKETING_VERSION` has no top-level key here. A hotfix PR from
another branch straight to `main` skips the check, so confirm the key by hand.

Top-level keys are `CFBundleShortVersionString` values, in ascending order.
Each needs both locales — `zh-TW` and `en`; Chinese-family languages fall back
to `zh-TW` and the rest to `en`, so those two are the whole surface. Each row
is an SF Symbol, a short headline and one line of detail — Apple's What's New
layout:

```json
  "<NEW>": {
    "zh-TW": {
      "title": "<NEW> 更新內容",
      "items": [
        { "symbol": "envelope.fill", "title": "...", "body": "..." }
      ]
    },
    "en": {
      "title": "What's new in <NEW>",
      "items": [
        { "symbol": "envelope.fill", "title": "...", "body": "..." }
      ]
    }
  }
```

- 1–5 rows, **user-facing outcomes only** — no internal refactors, no bug-fix
  plumbing the user never saw. This is App Store copy, not a changelog.
- For a fix-only release, the rows are the fixes a user would notice.
- `title` is a few words naming the feature; `body` is one short line without
  a closing `。` / `.`, same voice as the newest entries.
- `symbol` is an SF Symbol name that exists on the deployment target (check it
  in the SF Symbols app); use the same symbol in both locales.
- The zh and en lists are translations of each other: same count, same order.
- Older entries carry `highlights: ["..."]` instead of `items` and still
  render, as bulleted sentences. Write new entries with `items`.
- Append the block at the end, keep 2-space indent, and re-validate:
  `jq -e 'has("<NEW>")' swift/TigerDuck/whatsnew.json`
- Reuse the step 3 highlights as the source, then trim them to what a user
  would actually notice.

Feature pages — a demo of a new feature, or a question such as "apply the
recommended layout?" — come before their version's summary and are **not** part of a bump.
They're Swift in `swift/TigerDuck/Features/Updates/WhatsNewCatalog.swift`, keyed
by the same version, with their copy inline in the same two languages
(`WhatsNewText(en:zhHant:)`, not `app-translation`); they land with the feature
work. A bump only checks that any catalog key it ships matches `<NEW>`.

### 6. Commit

Stage exactly the files we touched — never `git add .` (the repo often has untracked `docs/website-spec.md`, dirty `app-translation` submodule pointer, `firebase-debug.log`, etc. that must NOT be in a release commit).

```bash
git add swift/TigerDuck.xcodeproj/project.pbxproj swift/TigerDuck/whatsnew.json README.md README.en.md
```

Commit message — English, no `Co-Authored-By` (per global preference):

```text
chore(release): bump marketing version to <NEW>

- pbxproj: 10 shipping MARKETING_VERSION lines (5 targets x Debug/Release) <PREV> -> <NEW>
- pbxproj: 18 CURRENT_PROJECT_VERSION lines <PREV_BUILD> -> <NEW_BUILD>, matching Xcode Cloud
- whatsnew.json: add the <NEW> entry in zh-TW and en
- README.md / README.en.md: badge bumped to v<NEW>
- Highlights:
  * <bullet 1>
  * <bullet 2>
  * <bullet 3>
```

After commit:

```bash
git log --oneline -3
git status      # should be clean of release files; submodule/untracked unrelated files allowed
```

### 7. Publish the GitHub release (after the tag)

The release PR from `dev` to `main` merges first, and the signed tag `v<NEW>` goes on its merge
commit; both wait for the user's go-ahead. Then the tag gets a GitHub release, written in both
languages in one body.

```bash
prev=$(git tag -l 'v*' --sort=-v:refname | sed -n 2p)                                  # the tag before v<NEW>
git log "$prev..v<NEW>" --merges --format='%s|%b' | grep 'Merge pull request'          # the PRs
git log "$prev..v<NEW>" --no-merges --format='%ae %H' | sort -u -k1,1                   # one commit per author
gh api repos/tigerduck-app/tigerduck-app/commits/<sha> --jq .author.login              # author -> GitHub login
```

Leave bots (dependabot, github-actions) out of the contributors.

```markdown
### 重點
- <one line per change a user notices, naming several features in one line> (#123 #124)

### Highlights
- <the same lines in English, same order> (#123 #124)

### 貢獻者 · Contributors
@login1 @login2

**發布日期 · Released**: YYYY-MM-DD · **Full Changelog**: https://github.com/tigerduck-app/tigerduck-app/compare/v<PREV>...v<NEW>
```

- Summarize, never list every PR: 1–6 lines, each citing the PRs behind it. A large release splits
  into `### 新功能` + `### 改進與修正` and `### New` + `### Improvements and fixes`.
- Start from the `whatsnew.json` entry and add what it leaves out (Mac, Watch, widgets); skip
  refactors, CI, tests and dependency bumps users never notice.
- No user counts, no ids, and no security detail beyond what the PR title already says in public.
- Write the notes to a file and show it to the user; publish only after they approve:

```bash
gh release create "v<NEW>" -R tigerduck-app/tigerduck-app --verify-tag --title "v<NEW>" --notes-file <notes.md> --latest
```

## Build-number-only bumps

Sometimes the marketing version stays put and only the build number moves —
typically because a hotfix shipped from `main` and consumed the build number
`dev` was going to use, or Xcode Cloud's count moved past the repo's. Only the
18 `CURRENT_PROJECT_VERSION` lines change:

```bash
sed -i '' 's|CURRENT_PROJECT_VERSION = <PREV>;|CURRENT_PROJECT_VERSION = <NEW>;|g' swift/TigerDuck.xcodeproj/project.pbxproj
```

Do **not** touch the READMEs for one of these — no marketing version changed,
so the badge stays as it is, and no GitHub release is published. Commit on its own
as `chore(release): bump build number to <NEW> for v<MARKETING>`.

Check both branches before picking the number. If `main` shipped a hotfix
while `dev` was in flight, the two can be sitting on the *same* build with
different marketing versions, and App Store Connect will reject the second
upload:

```bash
git show origin/main:swift/TigerDuck.xcodeproj/project.pbxproj | grep -oE '(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = [^;]*;' | sort | uniq -c
```

## Conventions cheat sheet

- **Build number moves with every marketing bump.** `CURRENT_PROJECT_VERSION` +1 on all 18 lines, kept equal to the build number Xcode Cloud shows.
- **Two READMEs always move together.** Never update one without the other.
- **`whatsnew.json` moves with them.** Every marketing bump gets an entry, both locales, fix-only releases included.
- **Badge color is `00BB00`** (green). Don't switch palette.
- **Every tag gets a GitHub release** in zh-Hant and English, with contributors and a Full Changelog link; the READMEs keep no version history or roadmap.
- **Commit type:** `chore(release):` for version bumps, `docs(README):` for follow-up doc-only fixes.
- **No `Co-Authored-By`** trailer.
- **Body language:** English, bullet list with `-` and nested `*`.
- **Stage explicitly** — never `git add -A` / `git add .` in this skill.
- **Don't include the `app-translation` submodule pointer** in the release commit unless the user explicitly asks. Submodule bumps are their own commit (`chore(app-translation): bump submodule to <sha>`).
- **Don't touch the 8 `MARKETING_VERSION = 1.0;` placeholder lines** in pbxproj — those are the test targets.

## Verification before commit

- [ ] The local review of `origin/main...origin/dev` (step 1a) ended with nothing High or above
- [ ] `grep -c "MARKETING_VERSION = <NEW>;" swift/TigerDuck.xcodeproj/project.pbxproj` → exactly **10**
- [ ] `grep -c "CURRENT_PROJECT_VERSION = <NEW_BUILD>;" swift/TigerDuck.xcodeproj/project.pbxproj` → exactly **18**
- [ ] `tools/run_python.sh tools/check_app_icon.py` passes: the primary icon is the portal's iOS Default
- [ ] `whatsnew.json` has a `<NEW>` key with both `zh-TW` and `en`, and still parses
- [ ] Both READMEs have the new badge URL and link target
- [ ] Commit body is in English, no `Co-Authored-By`
- [ ] `git status` after commit shows only unrelated untracked/dirty files (submodule pointer, ad-hoc docs)

## Anti-patterns

- ❌ Updating only the Chinese README — the English one drifts and stops matching.
- ❌ Shipping a marketing bump with no `whatsnew.json` entry — the update sheet loses that version's summary, or never appears when the upgrade brings nothing else, and the app never warns you; only the `dev` → `main` CI check catches it.
- ❌ Pasting the release notes verbatim into `whatsnew.json` — the release is a changelog, the JSON is App Store copy.
- ❌ Listing every PR in a GitHub release — summarize and cite the PRs behind each line.
- ❌ Adding a version-history row or a roadmap item back to the READMEs — those live on GitHub Releases and Milestones.
- ❌ Writing a new `whatsnew.json` entry as `highlights` — it renders as plain bullets; new entries use `items` rows.
- ❌ Bumping `MARKETING_VERSION = 1.0;` placeholders — these are test targets, not shippable.
- ❌ Bumping the marketing version but not the build number — the repo's build drifts from what Xcode Cloud shows.
- ❌ Squashing the app-translation submodule bump into the release commit — keep them separate so reverting a release doesn't unwind translations.
- ❌ Using `git add .` — too greedy for this repo's working tree.
- ❌ Leaving the badge URL pointing at the old release tag.
