import contextlib
import importlib.util
import io
import tempfile
import unittest
from pathlib import Path

HAS_PACKAGES = all(importlib.util.find_spec(name) for name in ("PIL", "imagequant"))
if HAS_PACKAGES:
    from PIL import Image, ImageCms

    import reduce_icon_layers


@unittest.skipUnless(HAS_PACKAGES, "uv run --with pillow --with imagequant")
class ReduceTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.addCleanup(setattr, reduce_icon_layers, "ICONS", reduce_icon_layers.ICONS)
        reduce_icon_layers.ICONS = Path(folder.name)
        self.layer = Path(folder.name) / "Duck.icon" / "Assets" / "00_duck.png"
        self.layer.parent.mkdir(parents=True)

    def gradient(self, mode: str) -> "Image.Image":
        image = Image.new(mode, (64, 64))
        image.putdata([(x * 4, y * 4, 128, 255 - x)[: len(mode)] for y in range(64) for x in range(64)])
        return image

    def reduce(self) -> bytes:
        with contextlib.redirect_stdout(io.StringIO()):
            reduce_icon_layers.main()
        return self.layer.read_bytes()

    def test_a_layer_keeps_its_size_type_and_profile_and_a_second_run_leaves_it(self):
        profile = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
        for mode in ("RGB", "RGBA"):
            self.gradient(mode).save(self.layer, icc_profile=profile)
            first = self.reduce()
            with Image.open(self.layer) as image:
                self.assertEqual((image.mode, image.size, image.info["icc_profile"]), (mode, (64, 64), profile))
                self.assertLessEqual(len(image.getcolors(64 * 64)), 256)
            self.assertEqual(self.reduce(), first, mode)

    def test_a_layer_with_few_colors_is_left_alone(self):
        Image.new("RGBA", (8, 8), (1, 2, 3, 4)).save(self.layer)
        before = self.layer.read_bytes()
        self.assertEqual(self.reduce(), before)

    def test_another_kind_of_image_is_refused_and_left_alone(self):
        for image, options in ((Image.new("I;16", (8, 8)), {}), (self.gradient("RGB"), {"transparency": (0, 0, 128)})):
            image.save(self.layer, **options)
            before = self.layer.read_bytes()
            with self.assertRaisesRegex(SystemExit, "00_duck.png is not a plain"):
                self.reduce()
            self.assertEqual(self.layer.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
