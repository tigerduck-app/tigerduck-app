"""Tests for the release-bump skill's tag-release.sh: python3 -m unittest discover -s tools -p 'test_*.py'"""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / ".agents/skills/release-bump/tag-release.sh"
TAG = "refs/tags/v4.2.11"

FAKES = {
    "sleep": "exit 0",
    "git": """case "$*" in
  *" push -q origin "*) echo "${@: -1}" >> "${PUSHES}" ;;
  *" fetch -q origin main") ;;
  *" push "* | *" fetch "*) exit 1 ;;
  "show "*) echo "MARKETING_VERSION = 4.2.11;" ;;
  rev-parse* | rev-list*) echo c0ffee ;;
esac""",
    "gh": """pushes=$(grep -c '^refs' "${PUSHES}")
if ((pushes >= DOWN_AT)); then echo '{"message": "Server Error"}'; exit 1; fi
[[ "$2" == repos/*/commits/c0ffee/statuses* && "$3" == --jq ]] || exit 1
build='{"context": "CI/CD Main", "description": "queued", "target_url": "https://appstoreconnect.apple.com/teams/1"}'
other='{"context": "local/phone", "description": "Passed", "target_url": null}'
if ((pushes >= BUILD_AT)); then statuses="[${other}, ${build}]"; else statuses="[${other}]"; fi
echo "${statuses}" | jq -r "$4"
""",
}


@unittest.skipUnless(shutil.which("jq"), "jq is not installed")
class TagReleaseTests(unittest.TestCase):
    def release(self, build_at: int = 9, down_at: int = 9) -> tuple[int, list[str]]:
        with tempfile.TemporaryDirectory() as folder:
            pushes = Path(folder, "pushes")
            pushes.touch()
            for name, body in FAKES.items():
                fake = Path(folder, name)
                fake.write_text(f"#!/usr/bin/env bash\n{body}\n")
                fake.chmod(0o755)
            env = os.environ | {
                "PATH": f"{folder}{os.pathsep}{os.environ['PATH']}",
                "PUSHES": str(pushes),
                "BUILD_AT": str(build_at),
                "DOWN_AT": str(down_at),
            }
            done = subprocess.run([SCRIPT, "4.2.11", "c0ffee"], env=env, capture_output=True, timeout=30)
            return done.returncode, pushes.read_text().split()

    def test_a_started_build_ends_the_pushes(self) -> None:
        self.assertEqual(self.release(build_at=1), (0, [TAG]))
        self.assertEqual(self.release(build_at=2), (0, [TAG, f":{TAG}", TAG]))

    def test_the_tag_is_pushed_again_at_most_twice(self) -> None:
        self.assertEqual(self.release(), (1, [TAG, f":{TAG}", TAG, f":{TAG}", TAG]))

    def test_no_answer_from_github_never_pushes_again(self) -> None:
        self.assertEqual(self.release(down_at=1), (2, [TAG]))

    def test_a_commit_already_built_is_not_tagged(self) -> None:
        self.assertEqual(self.release(build_at=0), (2, []))


if __name__ == "__main__":
    unittest.main()
