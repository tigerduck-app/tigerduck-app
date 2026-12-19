import importlib.util
import json
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

import screen_check

HAS_PILLOW = importlib.util.find_spec("PIL") is not None


class ClassifyTests(unittest.TestCase):
    def test_threshold_splits_small_from_changed(self):
        self.assertEqual(screen_check.classify(0), screen_check.SAME)
        self.assertEqual(screen_check.classify(0.001), screen_check.SMALL)
        self.assertEqual(screen_check.classify(0.0011), screen_check.CHANGED)

    def test_chunks_keep_order_and_size(self):
        self.assertEqual(screen_check.chunks(list(range(5)), 2), [[0, 1], [2, 3], [4]])


class StoreTests(unittest.TestCase):
    def test_store_numbers_versions_and_keeps_the_newest(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            shots = root / "shots"
            shots.mkdir()
            (shots / "home-light.png").write_bytes(b"png")
            (shots / "home-failed.txt").write_text("not a shot")
            store = root / "store"
            made = [
                screen_check.store_version(shots, store, keep=2, meta={"commit": str(n)}, now=datetime(2026, 12, 18, 9, n))
                for n in range(3)
            ]
            kept = screen_check.versions(store)
            self.assertEqual([path.name for path in kept], ["0002-20261218-0901", "0003-20261218-0902"])
            self.assertEqual(kept, made[1:])
            self.assertEqual(sorted(path.name for path in kept[-1].iterdir()), ["home-light.png", "meta.json"])
            self.assertEqual(json.loads((kept[-1] / "meta.json").read_text())["commit"], "2")
            self.assertEqual(screen_check.main(["latest", str(store)]), 0)

    def test_store_refuses_a_folder_without_shots(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "shots").mkdir()
            with self.assertRaises(ValueError):
                screen_check.store_version(root / "shots", root / "store", keep=15, meta={})
            self.assertEqual(screen_check.versions(root / "store"), [])

    def test_latest_of_an_empty_store_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(screen_check.main(["latest", str(Path(folder) / "none")]), 1)


class TilesTests(unittest.TestCase):
    def test_changed_shots_pair_old_with_new(self):
        with tempfile.TemporaryDirectory() as folder:
            report = Path(folder)
            results = [
                {"name": "a-light", "status": "same", "ratio": 0},
                {"name": "b-light", "status": "changed", "ratio": 0.02},
                {"name": "c-dark", "status": "new", "ratio": 0},
                {"name": "d-dark", "status": "missing", "ratio": 0},
                {"name": "e-dark", "status": "small", "ratio": 0.0005},
            ]
            (report / "report.json").write_text(json.dumps({"results": results}))
            names = [path.name for _, path in screen_check.tiles(report)]
            self.assertEqual(names, ["b-light-old.png", "b-light-boxed.png", "c-dark-new.png", "d-dark-old.png"])


@unittest.skipUnless(HAS_PILLOW, "Pillow is not installed")
class CompareTests(unittest.TestCase):
    def shot(self, folder: Path, name: str, changed_pixels: list[tuple[int, int]], step: int = 50):
        from PIL import Image

        image = Image.new("RGB", (100, 100), (200, 200, 200))
        for xy in changed_pixels:
            image.putpixel(xy, (200 + step, 200, 200))
        folder.mkdir(parents=True, exist_ok=True)
        image.save(folder / f"{name}.png")

    def test_compare_sorts_shots_by_how_much_they_moved(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            old, new = root / "old", root / "new"
            for name in ["same", "noise", "small", "changed", "gone"]:
                self.shot(old, name, [])
            self.shot(new, "same", [])
            self.shot(new, "noise", [(50, 50)], step=2)
            self.shot(new, "small", [(50, 50)])
            self.shot(new, "changed", [(x, 60) for x in range(10)])
            self.shot(new, "added", [])
            self.shot(new, "status-bar", [(x, 0) for x in range(100)])
            self.shot(old, "status-bar", [])
            results = screen_check.compare(old, new, root / "report", tolerance=2, threshold=0.0002, ignore_top=5)
            statuses = {shot.name: shot.status for shot in results}
            self.assertEqual(statuses, {
                "added": "new", "changed": "changed", "gone": "missing", "noise": "same",
                "same": "same", "small": "small", "status-bar": "same",
            })
            self.assertEqual(screen_check.main(["compare", str(old), str(new), str(root / "again")]), 1)
            pictures = screen_check.grid(root / "report", root / "grid", per_image=2)
            self.assertEqual(len(pictures), 2)
            screen_check.grid(root / "report", root / "grid", per_image=8)
            self.assertEqual(sorted(path.name for path in (root / "grid").iterdir()), ["screens-01.png"])

    def block(self, folder: Path, name: str, box: tuple[int, int, int, int], step: int = 50):
        from PIL import Image

        image = Image.new("RGB", (100, 100), (200, 200, 200))
        image.paste((200 + step, 200, 200), box)
        folder.mkdir(parents=True, exist_ok=True)
        image.save(folder / f"{name}.png")

    def test_a_block_drawn_a_pixel_away_is_no_change_but_a_move_or_a_removed_line_is(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in ("nudged", "moved"):
                self.block(root / "old", name, (40, 40, 60, 60))
            self.block(root / "old", "removed", (0, 50, 100, 51))
            self.block(root / "new", "nudged", (41, 39, 61, 59))
            self.block(root / "new", "moved", (43, 40, 63, 60))
            self.block(root / "new", "removed", (0, 0, 0, 0))
            results = screen_check.compare(
                root / "old", root / "new", root / "report", tolerance=screen_check.TOLERANCE, threshold=0.001, ignore_top=5
            )
            self.assertEqual(
                {shot.name: shot.status for shot in results}, {"moved": "changed", "nudged": "same", "removed": "changed"}
            )

    def test_a_faint_change_counts_once_it_covers_a_wide_area(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in ("shadow", "background"):
                self.block(root / "old", name, (0, 0, 0, 0))
            self.block(root / "new", "shadow", (10, 50, 90, 51), step=16)
            self.block(root / "new", "background", (0, 80, 100, 100), step=8)
            results = screen_check.compare(
                root / "old", root / "new", root / "report", tolerance=screen_check.TOLERANCE, threshold=0.001, ignore_top=5
            )
            self.assertEqual({shot.name: shot.status for shot in results}, {"background": "changed", "shadow": "same"})

    def test_regions_group_nearby_pixels(self):
        from PIL import Image

        mask = Image.new("L", (200, 200), 0)
        for xy in [(10, 10), (20, 15), (150, 150)]:
            mask.putpixel(xy, 255)
        self.assertEqual(screen_check.regions(mask), [(0, 0, 24, 24), (144, 144, 168, 168)])

    def test_a_new_size_is_a_change_whatever_the_threshold(self):
        from PIL import Image

        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for side, size in (("old", (100, 100)), ("new", (100, 120))):
                (root / side).mkdir()
                Image.new("RGB", size, (0, 0, 0)).save(root / side / "page.png")
            results = screen_check.compare(root / "old", root / "new", root / "report", tolerance=2, threshold=1, ignore_top=5)
            self.assertEqual(results[0].status, screen_check.CHANGED)

    def test_a_shot_no_taller_than_the_status_bar_is_compared_whole(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.shot(root / "old", "page", [])
            self.shot(root / "new", "page", [(x, 1) for x in range(100)])
            results = screen_check.compare(root / "old", root / "new", root / "report", tolerance=2, threshold=0.001, ignore_top=186)
            self.assertEqual(results[0].status, screen_check.CHANGED)

    def test_a_pages_ignored_rectangle_is_left_out(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            original = screen_check.IGNORED
            screen_check.IGNORED = {"library": ((10, 10, 30, 30),)}
            inside = [(x, 20) for x in range(10, 30)]
            try:
                for name, changed in (("library-dark", inside), ("library-light", inside + [(50, 50)]),
                                      ("library-preview", inside), ("home-dark", inside)):
                    self.shot(root / "old", name, [])
                    self.shot(root / "new", name, changed)
                results = screen_check.compare(root / "old", root / "new", root / "report", tolerance=2, threshold=0.0001, ignore_top=5)
            finally:
                screen_check.IGNORED = original
            status = {shot.name: shot.status for shot in results}
            self.assertEqual(status, {"home-dark": screen_check.CHANGED, "library-dark": screen_check.SAME,
                                      "library-light": screen_check.CHANGED, "library-preview": screen_check.CHANGED})

    def test_an_ignored_rectangle_leaves_the_area_once(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.shot(root / "old", "page", [])
            self.shot(root / "new", "page", [(50, 50)])
            ratio, _ = screen_check.difference(
                root / "old" / "page.png", root / "new" / "page.png", tolerance=2, ignore_top=5, ignored=((10, 0, 30, 30),)
            )
            # 100 x 95 below the status bar, less the 20 x 25 of the rectangle under it.
            self.assertAlmostEqual(ratio, 1 / (100 * 95 - 20 * 25))

    def test_the_library_rectangle_covers_its_countdown(self):
        # Where the countdown differed between two runs on 2026-12-19.
        left, upper, right, bottom = screen_check.IGNORED["library"][0]
        self.assertTrue(left <= 461 and upper <= 1575 and right >= 738 and bottom >= 1637)

if __name__ == "__main__":
    unittest.main()
