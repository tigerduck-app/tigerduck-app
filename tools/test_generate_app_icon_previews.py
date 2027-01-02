"""Tests for tools/generate_app_icon_previews.py: python3 -m unittest discover -s tools -p 'test_*.py'"""
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import generate_app_icon_previews as previews


class CheckTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.icons = self.root / "AppIcons"
        self.digests = self.root / "digests.json"
        self.document("Duck")
        self.render("Duck")

    def document(self, name, root="AppIcons"):
        assets = self.root / root / f"{name}.icon" / "Assets"
        assets.mkdir(parents=True)
        (assets / "00_duck.png").write_bytes(b"duck")
        (self.root / root / f"{name}.icon" / "icon.json").write_text('{"groups": []}')

    def render(self, name):
        document = previews.documents(self.icons)[name]
        for folder, contents in previews.pictures(self.icons, name, document).items():
            folder.mkdir(parents=True)
            for image in json.loads(contents)["images"]:
                (folder / image["filename"]).write_bytes(b"png")
            (folder / "Contents.json").write_text(contents)
        recorded = previews.read_digests(self.digests)
        recorded[name] = previews.digest(document)
        self.digests.write_text(json.dumps(recorded))

    def problems(self):
        return previews.problems(self.icons, self.digests)

    def contents(self):
        return {path: path.read_bytes() for path in self.icons.rglob("*") if path.is_file()}

    def test_current_previews_pass(self):
        self.assertEqual(self.problems(), [])

    def test_a_changed_layer_makes_the_previews_stale(self):
        (self.icons / "Duck.icon" / "Assets" / "00_duck.png").write_bytes(b"santa duck")
        self.assertEqual(self.problems(), ["Duck: pictures older than Duck.icon"])

    def test_a_renamed_layer_makes_the_previews_stale(self):
        assets = self.icons / "Duck.icon" / "Assets"
        (assets / "00_duck.png").rename(assets / "00_tiger_duck.png")
        self.assertEqual(self.problems(), ["Duck: pictures older than Duck.icon"])

    def test_finder_metadata_is_not_a_change(self):
        (self.icons / "Duck.icon" / ".DS_Store").write_bytes(b"finder")
        self.assertEqual(self.problems(), [])

    def test_a_new_document_needs_previews(self):
        self.document("Tiger")
        self.assertEqual(self.problems(), ["Tiger: pictures missing or left over"])

    def test_a_document_in_a_subfolder_needs_previews(self):
        self.document("Seasonal/Tiger")
        self.assertEqual(self.problems(), ["Tiger: pictures missing or left over"])

    def test_two_documents_with_one_name_fail(self):
        self.document("Seasonal/Duck")
        with self.assertRaisesRegex(SystemExit, "share the asset name Duck"):
            self.problems()

    def test_a_missing_dark_preview_fails(self):
        (previews.imageset(self.icons, "Duck") / "Duck-dark.png").unlink()
        self.assertEqual(self.problems(), ["Duck: pictures missing or left over"])

    def test_previews_of_a_deleted_document_fail(self):
        shutil.rmtree(self.icons / "Duck.icon")
        self.assertEqual(self.problems(), ["Duck: previews, a picture or a digest of a document that is gone"])

    def test_a_flat_icon_needs_its_picture_and_one_preview(self):
        self.document("Cow", "AppIconSources")
        self.assertEqual(self.problems(), ["Cow: pictures missing or left over"])
        self.render("Cow")
        self.assertEqual(self.problems(), [])
        (previews.appiconset(self.icons, "Cow") / "Cow.png").unlink()
        self.assertEqual(self.problems(), ["Cow: pictures missing or left over"])

    def test_an_icon_made_flat_drops_its_dark_preview(self):
        sources = previews.sources(self.icons)
        sources.mkdir()
        (self.icons / "Duck.icon").rename(sources / "Duck.icon")
        self.assertEqual(self.problems(), ["Duck: pictures missing or left over"])

    def test_an_icon_made_glass_drops_its_flat_picture(self):
        self.document("Cow", "AppIconSources")
        self.render("Cow")
        (previews.sources(self.icons) / "Cow.icon").rename(self.icons / "Cow.icon")
        (previews.imageset(self.icons, "Cow") / "Cow-dark.png").write_bytes(b"png")
        self.assertEqual(self.problems(), ["Cow: a flat picture beside the glass icon of the same name"])

    @unittest.skipIf(previews.resvg_py is None, "needs pillow and resvg-py: uv run --with pillow --with resvg-py")
    def test_a_flat_picture_is_its_layers_front_first_cut_to_the_canvas(self):
        self.document("Cow", "AppIconSources")
        document = previews.sources(self.icons) / "Cow.icon"
        drawn = {
            "back.svg": '<rect x="-80" y="-80" width="1184" height="1184" fill="#00f"/><rect width="1024" height="1024" fill="#f00"/>',
            "front.svg": '<rect width="512" height="1024" fill="#0f0"/>',
        }
        for name, shapes in drawn.items():
            svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="1184" height="1184" viewBox="-80 -80 1184 1184">{shapes}</svg>'
            (document / "Assets" / name).write_text(svg)
        groups = [{"layers": [{"image-name": name}]} for name in ("front.svg", "back.svg")]
        (document / "icon.json").write_text(json.dumps({"groups": groups}))

        picture = previews.flat_picture(document)

        self.assertEqual((picture.size, picture.mode), ((1024, 1024), "RGB"))
        places = [(0, 0), (500, 1023), (524, 0), (1023, 1023)]
        self.assertEqual([picture.getpixel(place) for place in places], [(0, 255, 0), (0, 255, 0), (255, 0, 0), (255, 0, 0)])

    def test_a_render_that_fails_leaves_the_pictures_alone(self):
        before = self.contents()
        with mock.patch.multiple(previews, resvg_py=object(), ictool=lambda: "ictool"):
            with mock.patch.object(previews, "render", side_effect=subprocess.CalledProcessError(1, "ictool")):
                with self.assertRaises(subprocess.CalledProcessError):
                    previews.generate(self.icons, self.digests)
        self.assertEqual(self.contents(), before)
        self.assertEqual(self.problems(), [])

    def test_the_committed_previews_are_current(self):
        self.assertEqual(previews.problems(), [])


if __name__ == "__main__":
    unittest.main()
