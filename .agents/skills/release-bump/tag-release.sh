#!/usr/bin/env bash
# Usage: tag-release.sh <version, e.g. 4.2.11> <merge commit on main>
# Pushes the signed tag and waits a minute for Xcode Cloud to start building it. Not every tag push
# starts a build, so it pushes the tag again, at most twice.
# Exits 0 once a build started, 1 when none did, and 2 when it stopped and pushed nothing more.
set -u
version="${1:?version}"
tag="v${version}"
repo=tigerduck-app/tigerduck-app

stop() {
  echo "$*" >&2
  exit 2
}

github() {
  git -c credential.helper= -c 'credential.helper=!gh auth git-credential' \
    -c 'url.https://github.com/.insteadOf=git@github.com:' "$@"
}

# The commit status appears seconds after a build is queued, the check runs up to a minute later.
builds() {
  gh api "repos/${repo}/commits/${commit}/statuses?per_page=100" --jq \
    '.[] | select(.target_url // "" | startswith("https://appstoreconnect.apple.com/")) | "\(.context): \(.description), \(.created_at)"'
}

github fetch -q origin main || exit 2
commit="$(git rev-parse -q --verify "${2:?merge commit}^{commit}")" || stop "no commit $2"
git rev-list --first-parent FETCH_HEAD | grep -qx "${commit}" || stop "${commit} is not a merge commit on main"
git show "${commit}:swift/TigerDuck.xcodeproj/project.pbxproj" | grep -qF "MARKETING_VERSION = ${version};" ||
  stop "${commit} is not version ${version}"
started="$(builds)" || stop "GitHub did not answer"
[[ -z "${started}" ]] || stop "Xcode Cloud already built ${commit}: ${started}"

git rev-parse -q --verify "refs/tags/${tag}" > /dev/null || git tag -s "${tag}" "${commit}" -m "${tag}" || exit 2
[[ "$(git rev-parse "${tag}^{commit}")" == "${commit}" ]] || stop "${tag} names another commit"
git verify-tag "${tag}" 2> /dev/null || stop "${tag} has no valid signature"

for push in 1 2 3; do
  if ((push > 1)); then
    github push -q origin ":refs/tags/${tag}" || exit 2
  fi
  github push -q origin "refs/tags/${tag}" || stop "${tag} is not on GitHub: run this again"
  echo "${tag}: push ${push}"
  for _ in {1..12}; do
    sleep 5
    if started="$(builds)"; then
      answered=true
      [[ -z "${started}" ]] || { echo "${started}"; exit 0; }
    else
      answered=false
    fi
  done
  "${answered}" || stop "GitHub did not answer: look for a build in App Store Connect before pushing ${tag} again"
done
echo "no build started for ${tag}" >&2
exit 1
