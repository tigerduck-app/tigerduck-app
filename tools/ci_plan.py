#!/usr/bin/env python3
"""Which macOS jobs a run of .github/workflows/tests.yaml needs, decided on a Linux runner.

GitHub has few macOS runners: a job that took one only to skip its steps waited for it like any
other, and failed the run when none came. Reads the changed files, one a line, and prints the
workflow's outputs. The environment gives EVENT, BASE_REF and LOCAL_PASSES, the `local/<suite>`
commit statuses that passed on the head: a maintainer's own run of the same suite stands in for the
job on a pull request to dev, never on one to main.

    git diff --name-only HEAD^1 HEAD | EVENT=pull_request BASE_REF=dev LOCAL_PASSES= tools/run_python.sh tools/ci_plan.py
"""

from __future__ import annotations

import json
import os
import re
import sys

WORKFLOW = ".github/workflows/tests.yaml"
DOCUMENTATION = re.compile(r"\.md$|^(docs|openspec|api-poc|\.claude|\.agents|\.greptile|\.github/ISSUE_TEMPLATE)/|^LICENSE")
PACKAGES = {"swiftmail": "swift/Packages/SwiftMail/", "core": "swift/Packages/TigerDuckCore/"}

PHONE = {"scheme": "TigerDuck", "runtime": "iOS", "device": "iPhone 18 Pro", "only_testing": "TigerDuckTests",
         "build": "phone", "screens": ""}
LEGS = {
    "phone": PHONE,
    # One at a time the on-screen tests take over twenty minutes on the runner, so two legs share
    # them. Each builds from the phone leg's cache and saves none.
    "screens-1": {**PHONE, "screens": "1"},
    "screens-2": {**PHONE, "screens": "2"},
    # The watch app is a companion app with its own scheme and destination; Xcode pairs the watch
    # simulator with a phone one. The scheme builds the phone app for running only: built for
    # testing on a watch destination it compiled twice the phone leg's code.
    "watch": {"scheme": "TigerDuckWatch Watch App", "runtime": "watchOS", "device": "Apple Watch Series 12 (46mm)",
              "only_testing": "", "build": "watch", "screens": ""},
}


def jobs(event: str, base: str, files: list[str], passed: set[str]) -> set[str]:
    """The names of the jobs to run: the legs, `mac`, `xcode26`, `swiftmail` and `core`."""
    if event == "workflow_dispatch":
        return {"screens-1", "screens-2"}
    if files and all(DOCUMENTATION.search(path) for path in files):
        return set()
    wanted = {"phone", "watch", "mac", "xcode26"}
    if event != "pull_request":
        return wanted
    workflow_changed = WORKFLOW in files
    wanted |= {name for name, folder in PACKAGES.items()
               if workflow_changed or any(path.startswith(folder) for path in files)}
    if base == "main" or workflow_changed:
        return wanted
    return wanted - passed


def main() -> int:
    files = [line for line in sys.stdin.read().splitlines() if line]
    passed = {name.removeprefix("local/") for name in os.environ.get("LOCAL_PASSES", "").split()}
    wanted = jobs(os.environ["EVENT"], os.environ.get("BASE_REF", ""), files, passed)
    legs = [{"leg": name, **leg} for name, leg in LEGS.items() if name in wanted]
    print(f"legs={json.dumps(legs)}")
    for name in ("mac", "xcode26", *PACKAGES):
        print(f"{name}={json.dumps(name in wanted)}")
    print(f"to run: {', '.join(sorted(wanted)) or 'nothing'}; passed locally: {', '.join(sorted(passed)) or 'nothing'}",
          file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
