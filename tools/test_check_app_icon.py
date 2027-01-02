"""Tests for tools/check_app_icon.py: python3 -m unittest discover -s tools -p 'test_*.py'"""
import io
import unittest
import urllib.error
from unittest import mock

import check_app_icon as icon

SHIPPED = {"TigerDuck", "Naihu", "TigerDuckChristmas"}


def pbxproj(*names):
    return "\n".join(f"\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = {name};" for name in names) + (
        "\n\t\t\t\tMARKETING_VERSION = 4.2.4;\n\t\t\t\tMARKETING_VERSION = 1.0;\n"
    )


class CheckTests(unittest.TestCase):
    def test_glass_and_flat_icons_are_shipped_and_previews_are_not(self):
        shipped = icon.shipped_icons()
        self.assertLessEqual({"TigerDuckChristmas", "Naihu"}, shipped)
        self.assertFalse({name for name in shipped if name.endswith("Preview")})

    def test_primary_matching_the_first_shipped_icon_passes(self):
        project = pbxproj("TigerDuckChristmas", "TigerDuckChristmas", "AppIcon")
        self.assertEqual(icon.check(project, SHIPPED, ["Retired", "TigerDuckChristmas", "Naihu"]), [])

    def test_primary_behind_another_icon_fails_naming_both(self):
        problems = icon.check(pbxproj("Naihu", "Naihu"), SHIPPED, ["TigerDuckChristmas", "Naihu"])
        self.assertEqual(len(problems), 1)
        self.assertIn("Naihu", problems[0])
        self.assertIn("makes TigerDuckChristmas Default", problems[0])
        self.assertIn("--write", problems[0])

    def test_a_flat_default_is_refused_since_a_mac_build_cannot_have_it(self):
        with self.assertRaises(SystemExit) as raised:
            icon.check(pbxproj("TigerDuck"), SHIPPED, ["Naihu", "TigerDuck"], flat={"Naihu"})
        self.assertIn("Naihu.icon", str(raised.exception.code))
        self.assertEqual(icon.check(pbxproj("TigerDuck"), SHIPPED, ["TigerDuck", "Naihu"], flat={"Naihu"}), [])

    def test_write_names_the_default_on_every_shipped_primary_only(self):
        project = pbxproj("Naihu", '"Naihu"', "AppIcon")
        written = icon.set_primary(project, SHIPPED, "TigerDuckChristmas")
        self.assertEqual(icon.primary_icons(written, SHIPPED), {"TigerDuckChristmas"})
        self.assertEqual(written.count("ASSETCATALOG_COMPILER_APPICON_NAME = TigerDuckChristmas;"), 2)
        self.assertIn("ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;", written)
        self.assertEqual(icon.check(written, SHIPPED, ["TigerDuckChristmas", "Naihu"]), [])

    def test_an_order_without_a_shipped_icon_leaves_the_primary_default(self):
        self.assertEqual(icon.check(pbxproj("Naihu"), SHIPPED, []), [])
        self.assertEqual(icon.check(pbxproj("Naihu"), SHIPPED, ["Retired"]), [])

    def test_configurations_naming_different_primaries_fail(self):
        problems = icon.check(pbxproj("Naihu", "TigerDuck"), SHIPPED, ["Naihu"])
        self.assertEqual(problems, ["expected one primary icon from swift/AppIcons/, found ['Naihu', 'TigerDuck']"])

    def test_no_primary_from_the_documents_fails(self):
        self.assertEqual(
            icon.check(pbxproj("AppIcon"), SHIPPED, ["Naihu"]),
            ["expected one primary icon from swift/AppIcons/, found none"],
        )

    def test_the_app_version_is_the_first_marketing_version(self):
        self.assertEqual(icon.marketing_version(pbxproj("Naihu")), "4.2.4")

    def test_an_unreadable_answer_exits_with_an_error_line(self):
        refused = urllib.error.HTTPError(icon.APP_HOME, 403, "Forbidden", None, None)
        for answer in (refused, io.BytesIO(b"[]"), io.BytesIO(b"{}"), io.BytesIO(b"not json")):
            with self.subTest(answer=answer):
                opener = mock.MagicMock(side_effect=answer) if isinstance(answer, Exception) else mock.MagicMock()
                opener.return_value.__enter__.return_value = answer
                with mock.patch.object(icon.urllib.request, "urlopen", opener):
                    with self.assertRaises(SystemExit) as raised:
                        icon.fetch_order("4.2.4")
                self.assertTrue(str(raised.exception.code).startswith("error: "))

    def test_the_documents_name_the_shipped_icons(self):
        self.assertLessEqual(SHIPPED, icon.shipped_icons())


if __name__ == "__main__":
    unittest.main()
