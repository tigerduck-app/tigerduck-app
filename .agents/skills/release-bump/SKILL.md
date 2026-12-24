---
name: release-bump
description: Use when bumping TigerDuck's marketing version (vX.Y.Z) or only its build number, or preparing a dev → main release pull request — runs the local review every bump waits for, bumps project.pbxproj (marketing version and build number), adds the in-app whatsnew.json entry, refreshes the README.md + README.en.md version badge, creates a single chore(release) commit, and after the tag publishes the bilingual GitHub release. Trigger on phrases like "bump version", "bump the build number", "升版", "release X.Y.Z", "發 release", or whenever pbxproj's MARKETING_VERSION or CURRENT_PROJECT_VERSION changes are staged.
---

# TigerDuck release bump

One commit carries the whole bump. Ask only for what the repository cannot answer:

- **Version:** one SemVer step above `origin/main` (patch + 1, minor + 1 with patch 0, or a higher
  major with the rest 0; the major follows the backend API's). `version-bumped.yaml` fails a `dev` to
  `main` pull request otherwise. Read it from the `+` lines when pbxproj is already staged.
- **Build number:** `CURRENT_PROJECT_VERSION` + 1, unless the user names one. It equals the number
  Xcode Cloud shows for the release. If `origin/main` is already on it or higher, go above: App Store
  Connect refuses a reused one.
- **Highlights:** from the commits since the last bump, unless the user dictates them.

## 1. Audit

```bash
git status
git log --oneline "$(git log -1 --format=%h --grep='^chore(release): bump marketing version')"..HEAD
for ref in HEAD origin/main; do git show "${ref}:swift/TigerDuck.xcodeproj/project.pbxproj" | grep -oE '(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = [^;]*;' | sort | uniq -c; done
```

Not `git describe`: the tags sit on main's merge commits, which dev often does not contain.

The pbxproj has 18 `MARKETING_VERSION` lines: 10 of shipping targets (Debug and Release of TigerDuck,
TigerDuckLiveActivity, `watchkitapp`, Widgets and the Watch complication), which move together or
Apple rejects the build, and 8 test-target placeholders at `1.0`, which stay. All 18
`CURRENT_PROJECT_VERSION` lines move together. Targets get added, so trust the counts you see.

## 2. Review until nothing High is left

Every bump waits for a local review of everything the release ships,
`git diff origin/main...origin/dev`. High is a real user-facing bug, data loss, a privacy or security
problem, or a likely crash.

- Split a large diff by area into slices of about 5k changed lines, one read-only reviewer agent at a
  time, told to work alone. It reports Critical / High / Minor with file:line, a scenario and its
  confidence, and skips what an open issue tracks.
- Each Critical and High finding is fixed in its own pull request to `dev`, with a test that failed
  before. A fix that touches security, data loss, an account switch or a migration is reviewed again.
- A Minor finding never holds the release. It becomes an issue when a user could notice it, it risks
  data or security, or it takes over an hour; the rest are fixed in passing or dropped.
- The release pull request lists the review's fixes and closes their issues.

## 3. Edit

```bash
sed -i '' -e 's|MARKETING_VERSION = <PREV>;|MARKETING_VERSION = <NEW>;|g' \
          -e 's|CURRENT_PROJECT_VERSION = <PREV_BUILD>;|CURRENT_PROJECT_VERSION = <NEW_BUILD>;|g' \
          swift/TigerDuck.xcodeproj/project.pbxproj
tools/run_python.sh tools/check_app_icon.py --write   # the primary icon is the portal's Default
```

- **README.md and README.en.md**, both, around line 9: the version badge and its link,
  `https://img.shields.io/badge/Version-v<NEW>-00BB00?style=for-the-badge` and
  `https://github.com/tigerduck-app/tigerduck-app/releases/tag/v<NEW>`. The colour stays `00BB00`.
- **`swift/TigerDuck/whatsnew.json`**: the summary the app shows once after an update. Every
  marketing bump appends an entry, fix-only releases too. A version without one shows no summary and
  no error; `whatsnew-has-version.yaml` checks only `dev` to `main` pull requests, so check a hotfix
  to `main` by hand.

```json
  "<NEW>": {
    "zh-TW": { "title": "<NEW> 更新內容", "items": [ { "symbol": "envelope.fill", "title": "...", "body": "..." } ] },
    "en": { "title": "What's new in <NEW>", "items": [ { "symbol": "envelope.fill", "title": "...", "body": "..." } ] }
  }
```

- One to five rows, only outcomes a user notices: App Store copy, not a changelog. `title` names the
  feature in a few words, `body` is one sentence in the voice of the entries before it. The two
  languages are translations of each other, same rows, order and symbols.
- `symbol` is an SF Symbol that exists on the deployment target.
- The user approves the text before the commit.

Feature pages in `swift/TigerDuck/Features/Updates/WhatsNewCatalog.swift` land with their feature, not
with a bump. Check only that a catalog key it ships is `<NEW>`.

## 4. Check and commit

```bash
P=swift/TigerDuck.xcodeproj/project.pbxproj
grep -c "MARKETING_VERSION = <NEW>;" $P; grep -c "CURRENT_PROJECT_VERSION = <NEW_BUILD>;" $P   # 10 and 18
jq -e '."<NEW>" | .["zh-TW"].items and .en.items' swift/TigerDuck/whatsnew.json
git add $P swift/TigerDuck/whatsnew.json README.md README.en.md
```

Add nothing else, the `app-translation` pointer included: a submodule bump is its own commit, so a
reverted release does not undo translations.

```text
chore(release): bump marketing version to <NEW>

- pbxproj: MARKETING_VERSION <PREV> -> <NEW>, CURRENT_PROJECT_VERSION <PREV_BUILD> -> <NEW_BUILD>
- whatsnew.json: add the <NEW> entry in zh-TW and en
- README.md / README.en.md: badge bumped to v<NEW>
- Highlights:
  * <one line each>
```

**Only the build number moves** when a hotfix from `main` or an extra Xcode Cloud run used the one
`dev` had: raise the 18 lines by exactly 1, leave the READMEs, whatsnew and GitHub release alone, and commit
`chore(release): bump build number to <NEW_BUILD> for v<VERSION>`.

## 5. Tag and publish

The release pull request merges first, then the signed tag `v<NEW>` goes on its merge commit. Both
wait for the user's word at that moment.

```bash
.agents/skills/release-bump/tag-release.sh <NEW> <merge commit>   # needs gh signed in
```

Run it in the background: it can take four minutes, and stopping it midway can leave the tag off
GitHub. It signs and pushes the tag, waits a minute for Xcode Cloud to start building, and pushes the
tag again at most twice. Never push it again by hand while a build may have started: each build takes a
build number. Unless it exits 0, tell the user, who can see and start builds in App Store Connect.

The tag gets one GitHub release in both languages, only once the build started: pushing a tag again
deletes it first, which turns its release into a draft. The READMEs keep no version history or roadmap.

```bash
prev=$(git tag -l 'v*' --sort=-v:refname | sed -n 2p)
git log "$prev..v<NEW>" --merges --format='%s|%b' | grep 'Merge pull request'          # the PRs
git log "$prev..v<NEW>" --no-merges --format='%ae %H' | sort -u -k1,1                   # one commit per author
gh api repos/tigerduck-app/tigerduck-app/commits/<sha> --jq .author.login              # author -> login
```

```markdown
### 重點
- <one line per change a user notices> (#123 #124)

### Highlights
- <the same lines in English, same order> (#123 #124)

### 貢獻者 · Contributors
@login1 @login2

**發布日期 · Released**: YYYY-MM-DD · **Full Changelog**: https://github.com/tigerduck-app/tigerduck-app/compare/v<PREV>...v<NEW>
```

- One to six lines, never a list of every PR. A large release splits into `### 新功能` and
  `### 改進與修正`, `### New` and `### Improvements and fixes`.
- Start from the whatsnew entry and add what it leaves out (Mac, Watch, widgets). Skip refactors, CI,
  tests and dependency bumps. No bots among the contributors.
- No user counts, no ids, and no security detail beyond a PR title.
- Write it to a file, and publish once the user approves it:
  `gh release create "v<NEW>" -R tigerduck-app/tigerduck-app --verify-tag --title "v<NEW>" --notes-file <notes.md> --latest`
