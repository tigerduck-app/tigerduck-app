import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import extension_keys  # noqa: E402


class UsedKeysTests(unittest.TestCase):
    def used(self, source: str, translated: set[str]):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "View.swift"
            path.write_text(source, encoding="utf-8")
            return extension_keys.used_keys([path], translated, Path(tmp))

    def test_a_key_counts_wherever_its_literal_is(self):
        source = 'let a = language.string("in_class")\nlet b: [String] = ["no_classes"]\n// "in_a_comment"\n'
        keys, built = self.used(source, {"in_class", "no_classes", "in_a_comment", "unused"})
        self.assertEqual((keys, built), ({"in_class", "no_classes"}, []))

    def test_a_key_built_at_run_time_is_reported(self):
        for literal in [
            '"weekday_\\(day)"', '"weekday_\\(name(day))_short"', '"\\(prefix)_short"', '"weekday_" + day', 'prefix + "_short"',
            'String(format: "weekday_%@_short", day)', 'String(format: "weekday_%02d", day)', '#"weekday_\\#(day)"#',
            '"""\n    weekday_\\(names["a_\\(day)"])\n    """',
        ]:
            _, built = self.used(f"\nlet a = {literal}", {"weekday_mon", "weekday_mon_short"})
            self.assertEqual(len(built), 1, literal)
            self.assertTrue(built[0].startswith("View.swift:2: "), built)

    def test_other_text_with_gaps_is_no_key(self):
        for literal in ['"\\(room), \\(time)"', '"\\(a)_\\(b)"', '"%d"', '"Weekday_\\(day)"', '"cache_\\(day)"']:
            self.assertEqual(self.used(f"let a = {literal}", {"weekday_mon"}), (set(), []), literal)


class ListTests(unittest.TestCase):
    def test_every_extension_and_the_watch_app_has_a_list_and_the_app_none(self):
        names = set(extension_keys.targets())
        self.assertEqual({path.stem for path in extension_keys.LISTS.glob("*.txt")}, names)
        self.assertIn("TigerDuckWidgetsExtension", names)
        self.assertNotIn("TigerDuck", names)

    def test_a_list_missing_a_key_fails(self):
        translated = {key for path in extension_keys.LISTS.glob("*.txt") for key in path.read_text(encoding="utf-8").split()}
        with tempfile.TemporaryDirectory() as tmp:
            lists = Path(tmp)
            self.assertEqual(extension_keys.problems(lists=lists, translated=translated, write=True), [])
            victim = lists / "TigerDuckWidgetsExtension.txt"
            victim.write_text("".join(victim.read_text(encoding="utf-8").splitlines(True)[1:]), encoding="utf-8")
            self.assertEqual(len(extension_keys.problems(lists=lists, translated=translated)), 1)


@unittest.skipUnless(extension_keys.check_keys.REFERENCE.exists(), "needs the app-translation submodule")
class BuildTests(unittest.TestCase):
    """build_apple_lproj.sh as Xcode runs it."""

    def build(self, target: str) -> str:
        with tempfile.TemporaryDirectory() as tmp:
            environment = {
                "PATH": "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin", "TARGET_NAME": target, "TARGET_TEMP_DIR": tmp,
                "TARGET_BUILD_DIR": f"{tmp}/build", "UNLOCALIZED_RESOURCES_FOLDER_PATH": "X.appex",
            }
            script = Path(__file__).with_name("build_apple_lproj.sh")
            subprocess.run(["/bin/sh", str(script)], env=environment, check=True, capture_output=True)
            return (Path(tmp) / "build/X.appex/ja.lproj/Localizable.strings").read_text(encoding="utf-8")

    def test_an_extension_gets_its_keys_and_the_app_all(self):
        wanted = (extension_keys.LISTS / "TigerDuckWidgetsExtension.txt").read_text(encoding="utf-8").split()
        extension = self.build("TigerDuckWidgetsExtension")
        self.assertEqual([line.split('"')[1] for line in extension.splitlines()], wanted)
        self.assertGreater(len(self.build("TigerDuck").splitlines()), 1000)


if __name__ == "__main__":
    unittest.main()
