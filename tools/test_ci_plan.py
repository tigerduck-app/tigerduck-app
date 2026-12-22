"""Tests for tools/ci_plan.py: tools/run_python.sh -m unittest discover -s tools -p 'test_*.py'"""

import unittest

import ci_plan

APP = "swift/TigerDuck/Features/Home/HomeView.swift"
ALL = {"phone", "watch", "mac", "xcode26"}


class JobsTests(unittest.TestCase):
    def test_documentation_takes_no_macos_runner(self):
        for event in ("pull_request", "push"):
            self.assertEqual(ci_plan.jobs(event, "main", ["README.md", "docs/a.png", ".agents/skills/x/run.sh"], set()), set())

    def test_an_app_change_runs_the_suites_and_builds(self):
        self.assertEqual(ci_plan.jobs("pull_request", "dev", ["README.md", APP], set()), ALL)
        self.assertEqual(ci_plan.jobs("push", "", [APP], {"phone", "mac"}), ALL)

    def test_no_file_list_runs_everything(self):
        self.assertEqual(ci_plan.jobs("pull_request", "dev", [], set()), ALL)

    def test_a_package_runs_its_own_tests(self):
        self.assertEqual(ci_plan.jobs("pull_request", "dev", ["swift/Packages/SwiftMail/Package.swift"], set()), ALL | {"swiftmail"})
        self.assertEqual(ci_plan.jobs("pull_request", "dev", ["swift/Packages/TigerDuckCore/A.swift"], set()), ALL | {"core"})

    def test_a_local_pass_stands_in_on_dev_only(self):
        passed = {"phone", "watch", "mac"}
        self.assertEqual(ci_plan.jobs("pull_request", "dev", [APP], passed), {"xcode26"})
        self.assertEqual(ci_plan.jobs("pull_request", "main", [APP], passed), ALL)

    def test_a_change_to_the_workflow_runs_everything(self):
        self.assertEqual(ci_plan.jobs("pull_request", "dev", [ci_plan.WORKFLOW], ALL), ALL | {"swiftmail", "core"})

    def test_a_run_started_by_hand_runs_the_on_screen_tests(self):
        self.assertEqual(ci_plan.jobs("workflow_dispatch", "", [], set()), {"screens-1", "screens-2"})


if __name__ == "__main__":
    unittest.main()
