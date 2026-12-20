#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Compare the app's screens between versions: ScreenCheckTests' shots against the last approved set.

ScreenCheckTests (swift/TigerDuckUITests/) signs in as the demo account with the clock frozen and
shoots each page light and dark into .out/screens as <page>-<light|dark>.png. This script compares
such a folder with a baseline, keeps the approved sets, and draws what a reviewer looks at:

    uv run tools/screen_check.py compare <baseline dir or -> <shots dir> <report dir>
    uv run tools/screen_check.py grid <report dir> <out dir>
    uv run tools/screen_check.py store <shots dir> <store dir> [--keep 15] [--meta key=value ...]
    uv run tools/screen_check.py latest <store dir>

A pixel differs when a channel is more than --tolerance (20 of 255) from every pixel within one
pixel of it in the other shot, checked both ways, so an edge or a menu drawn a pixel away is not a
change and a line removed is. A fainter difference (more than 2) counts only once it covers over 2%
of the shot, such as a new background, so a small tint change is not seen. A shot passes on its own
when at most --threshold (0.1%) of its pixels differ, the status bar's rows (--ignore-top) and
the page's rectangles in IGNORED left out.
`compare` writes report.json and index.html with the old, new and difference images, and exits 1
when a shot changed past the threshold, is new or went missing, else 0. `grid` puts the shots to
review, old beside new with red boxes around the differences, at most 8 to an image. `store` keeps a folder as
the next version and deletes the oldest beyond --keep; `latest` prints the newest version's folder.
"""

from __future__ import annotations

import argparse
import html
import json
import shutil
import sys
from dataclasses import asdict, dataclass
from datetime import datetime
from pathlib import Path

# Two cards' shadows overlap in either order between runs: up to 16, over about 1% of a shot.
TOLERANCE = 20
THRESHOLD = 0.001
FAINT_TOLERANCE = 2
FAINT_SHARE = 0.02
# A menu or an edge is drawn a pixel away between runs.
SHIFT = 1
# The status bar of an iPhone 18 Pro at 3x: its clock and battery are the simulator's.
IGNORE_TOP = 186
# Rectangles of a page, light and dark, at 3x that change with the time the shot is taken.
IGNORED = {
    # The countdown under the library QR code.
    "library": ((450, 1565, 750, 1647),),
}
PER_IMAGE = 8
TILE_WIDTH = 402
KEEP = 15

SAME, SMALL, CHANGED, NEW, MISSING = "same", "small", "changed", "new", "missing"
TO_REVIEW = (CHANGED, NEW, MISSING)


@dataclass
class Shot:
    name: str
    status: str
    ratio: float = 0.0

    @property
    def needs_review(self) -> bool:
        return self.status in TO_REVIEW


def classify(ratio: float, threshold: float = THRESHOLD) -> str:
    if ratio == 0:
        return SAME
    return SMALL if ratio <= threshold else CHANGED


def shot_names(folder: Path | None) -> set[str]:
    if folder is None or not folder.is_dir():
        return set()
    return {path.stem for path in folder.glob("*.png")}


def difference(old: Path, new: Path, tolerance: int, ignore_top: int, shift: int = SHIFT, ignored=()):
    """The share of pixels that differ and the mask of them (white); None and a full mask for a new size."""
    from PIL import Image, ImageChops

    before = Image.open(old).convert("RGB")
    after = Image.open(new).convert("RGB")
    if before.size != after.size:
        return None, Image.new("L", after.size, 255)
    for box in ignored:
        after.paste(before.crop(box), box)
    top = ignore_top if after.height > ignore_top else 0
    box = (0, top, after.width, after.height)
    before, after = before.crop(box), after.crop(box)
    if ImageChops.difference(before, after).getbbox() is None:
        return 0.0, Image.new("L", (after.width, after.height + top), 0)
    gaps = ImageChops.lighter(nearest_gap(after, before, shift), nearest_gap(before, after, shift))
    histogram = gaps.histogram()
    area = after.width * after.height - sum(
        (right - left) * max(0, bottom - max(upper, top)) for left, upper, right, bottom in ignored
    )
    faint = sum(histogram[FAINT_TOLERANCE + 1:max(tolerance, FAINT_TOLERANCE) + 1]) / area
    limit = min(tolerance, FAINT_TOLERANCE) if faint > FAINT_SHARE else tolerance
    mask = Image.new("L", (after.width, after.height + top), 0)
    mask.paste(gaps.point(lambda value: 255 if value > limit else 0), (0, top))
    return mask.histogram()[255] / area, mask


def nearest_gap(shot, other, shift: int):
    """For each pixel of `shot`, the largest channel gap to the closest pixel within `shift` in `other`."""
    from PIL import ImageChops

    nearest = None
    for dy in range(-shift, shift + 1):
        for dx in range(-shift, shift + 1):
            moved = other.copy()
            moved.paste(other, (dx, dy))
            channels = ImageChops.difference(shot, moved).split()
            gap = ImageChops.lighter(ImageChops.lighter(channels[0], channels[1]), channels[2])
            nearest = gap if nearest is None else ImageChops.darker(nearest, gap)
    return nearest


def highlighted(new: Path, mask):
    """The new shot dimmed, with the pixels that differ in red."""
    from PIL import Image

    image = Image.open(new).convert("RGB")
    dimmed = Image.blend(image, Image.new("RGB", image.size, (255, 255, 255)), 0.55)
    red = Image.new("RGB", image.size, (230, 20, 20))
    return Image.composite(red, dimmed, mask.resize(image.size))


def regions(mask, cell: int = 24) -> list[tuple[int, int, int, int]]:
    """Boxes around the groups of differing pixels, merged at `cell` pixels apart."""
    from PIL import Image

    columns, rows = -(-mask.width // cell), -(-mask.height // cell)
    small = mask.convert("F").resize((columns, rows), Image.Resampling.BOX)
    marked = {(x, y) for y in range(rows) for x in range(columns) if small.getpixel((x, y))}
    found = []
    while marked:
        stack = [marked.pop()]
        left, top, right, bottom = stack[0][0], stack[0][1], stack[0][0], stack[0][1]
        while stack:
            x, y = stack.pop()
            left, top, right, bottom = min(left, x), min(top, y), max(right, x), max(bottom, y)
            for neighbor in ((x + dx, y + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
                if neighbor in marked:
                    marked.remove(neighbor)
                    stack.append(neighbor)
        found.append((left * cell, top * cell, min((right + 1) * cell, mask.width), min((bottom + 1) * cell, mask.height)))
    return sorted(found, key=lambda box: (box[1], box[0]))


def boxed(new: Path, mask):
    """The new shot as it is, with red boxes around what differs."""
    from PIL import Image, ImageDraw

    image = Image.open(new).convert("RGB")
    draw = ImageDraw.Draw(image)
    width = max(4, image.width // 200)
    for left, top, right, bottom in regions(mask.resize(image.size)):
        draw.rectangle((left - width, top - width, right + width, bottom + width), outline=(230, 20, 20), width=width)
    return image


def compare(baseline: Path | None, shots: Path, report: Path, tolerance: int, threshold: float, ignore_top: int):
    images = report / "img"
    images.mkdir(parents=True, exist_ok=True)
    results: list[Shot] = []
    for name in sorted(shot_names(baseline) | shot_names(shots)):
        old = baseline / f"{name}.png" if baseline else None
        new = shots / f"{name}.png"
        if old is None or not old.exists():
            shutil.copyfile(new, images / f"{name}-new.png")
            results.append(Shot(name, NEW))
            continue
        if not new.exists():
            shutil.copyfile(old, images / f"{name}-old.png")
            results.append(Shot(name, MISSING))
            continue
        ratio, mask = difference(old, new, tolerance, ignore_top, ignored=IGNORED.get(name.removesuffix("-light").removesuffix("-dark"), ()))
        shot = Shot(name, CHANGED, 1.0) if ratio is None else Shot(name, classify(ratio, threshold), ratio)
        if shot.status != SAME:
            shutil.copyfile(old, images / f"{name}-old.png")
            shutil.copyfile(new, images / f"{name}-new.png")
            highlighted(new, mask).save(images / f"{name}-diff.png")
            boxed(new, mask).save(images / f"{name}-boxed.png")
        results.append(shot)
    summary = {
        "baseline": str(baseline) if baseline else None,
        "shots": str(shots),
        "tolerance": tolerance,
        "faint_tolerance": FAINT_TOLERANCE,
        "faint_share": FAINT_SHARE,
        "shift": SHIFT,
        "threshold": threshold,
        "results": [asdict(shot) for shot in results],
    }
    (report / "report.json").write_text(json.dumps(summary, indent=2) + "\n")
    (report / "index.html").write_text(page(results))
    return results


def page(results: list[Shot]) -> str:
    def figure(shot: Shot) -> str:
        cells = []
        for kind in ("old", "new", "diff"):
            if (kind == "old" and shot.status == NEW) or (kind != "old" and shot.status == MISSING):
                continue
            if kind == "diff" and shot.status == NEW:
                continue
            cells.append(f'<figure><img src="img/{html.escape(shot.name)}-{kind}.png"><figcaption>{kind}</figcaption></figure>')
        ratio = f" {shot.ratio:.3%}" if shot.status in (CHANGED, SMALL) else ""
        return f'<section><h2>{html.escape(shot.name)} <small>{shot.status}{ratio}</small></h2><div class="row">{"".join(cells)}</div></section>'

    review = [shot for shot in results if shot.needs_review]
    small = [shot for shot in results if shot.status == SMALL]
    same = sum(1 for shot in results if shot.status == SAME)
    body = [f"<h1>Screen check</h1><p>{len(review)} to review, {len(small)} within the threshold, {same} unchanged.</p>"]
    body += [figure(shot) for shot in review]
    if small:
        body.append("<h1>Within the threshold</h1>")
        body += [figure(shot) for shot in small]
    style = (
        "body{font-family:-apple-system,sans-serif;margin:24px;background:#f4f4f6}"
        ".row{display:flex;gap:12px;flex-wrap:wrap}figure{margin:0}"
        "img{width:300px;border:1px solid #ccc}figcaption{font-size:12px;color:#555}small{color:#a33}"
    )
    return f'<!doctype html><meta charset="utf-8"><title>Screen check</title><style>{style}</style>{"".join(body)}\n'


def tiles(report: Path) -> list[tuple[str, Path]]:
    """The images a reviewer compares, old beside new, in the report's order."""
    summary = json.loads((report / "report.json").read_text())
    images = report / "img"
    shown: list[tuple[str, Path]] = []
    for result in summary["results"]:
        name, status = result["name"], result["status"]
        if status == NEW:
            shown.append((f"{name} (new)", images / f"{name}-new.png"))
        elif status == MISSING:
            shown.append((f"{name} (missing)", images / f"{name}-old.png"))
        elif status == CHANGED:
            shown.append((f"{name} old", images / f"{name}-old.png"))
            shown.append((f"{name} new {result['ratio']:.2%}", images / f"{name}-boxed.png"))
    return shown


def chunks(items: list, size: int) -> list[list]:
    return [items[start:start + size] for start in range(0, len(items), size)]


def grid(report: Path, out: Path, per_image: int = PER_IMAGE) -> list[Path]:
    from PIL import Image, ImageDraw

    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob("screens-*.png"):
        old.unlink()
    written = []
    columns = 4
    label = 28
    for index, group in enumerate(chunks(tiles(report), per_image), start=1):
        loaded = []
        for caption, path in group:
            image = Image.open(path).convert("RGB")
            height = round(image.height * TILE_WIDTH / image.width)
            loaded.append((caption, image.resize((TILE_WIDTH, height))))
        rows = chunks(loaded, columns)
        tile_height = max(image.height for _, image in loaded) + label
        sheet = Image.new("RGB", (columns * (TILE_WIDTH + 8), len(rows) * (tile_height + 8)), (255, 255, 255))
        draw = ImageDraw.Draw(sheet)
        for row_index, row in enumerate(rows):
            for column, (caption, image) in enumerate(row):
                x, y = column * (TILE_WIDTH + 8), row_index * (tile_height + 8)
                draw.text((x + 4, y + 6), caption, fill=(20, 20, 20))
                sheet.paste(image, (x, y + label))
        path = out / f"screens-{index:02d}.png"
        sheet.save(path, optimize=True)
        written.append(path)
    return written


def versions(store: Path) -> list[Path]:
    if not store.is_dir():
        return []
    return sorted(path for path in store.iterdir() if path.is_dir() and path.name[:4].isdigit())


def store_version(shots: Path, store: Path, keep: int, meta: dict[str, str], now: datetime | None = None) -> Path:
    if not shot_names(shots):
        raise ValueError(f"no shots in {shots}")
    existing = versions(store)
    number = int(existing[-1].name[:4]) + 1 if existing else 1
    stamp = (now or datetime.now()).strftime("%Y%m%d-%H%M")
    target = store / f"{number:04d}-{stamp}"
    # Written aside and renamed, so no reader takes a half-copied folder for the newest version.
    partial = store / f".{target.name}.partial"
    shutil.rmtree(partial, ignore_errors=True)
    partial.mkdir(parents=True)
    for path in sorted(shots.glob("*.png")):
        shutil.copyfile(path, partial / path.name)
    (partial / "meta.json").write_text(json.dumps({"created": stamp, **meta}, indent=2) + "\n")
    partial.rename(target)
    for old in versions(store)[:-keep]:
        shutil.rmtree(old)
    return target


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Compare the app's screens between versions.")
    commands = parser.add_subparsers(dest="command", required=True)
    compare_command = commands.add_parser("compare")
    compare_command.add_argument("baseline")
    compare_command.add_argument("shots", type=Path)
    compare_command.add_argument("report", type=Path)
    compare_command.add_argument("--tolerance", type=int, default=TOLERANCE)
    compare_command.add_argument("--threshold", type=float, default=THRESHOLD)
    compare_command.add_argument("--ignore-top", type=int, default=IGNORE_TOP)
    grid_command = commands.add_parser("grid")
    grid_command.add_argument("report", type=Path)
    grid_command.add_argument("out", type=Path)
    grid_command.add_argument("--per-image", type=int, default=PER_IMAGE)
    store_command = commands.add_parser("store")
    store_command.add_argument("shots", type=Path)
    store_command.add_argument("store", type=Path)
    store_command.add_argument("--keep", type=int, default=KEEP)
    store_command.add_argument("--meta", action="append", default=[], metavar="KEY=VALUE")
    latest_command = commands.add_parser("latest")
    latest_command.add_argument("store", type=Path)
    args = parser.parse_args(argv)

    if args.command == "compare":
        baseline = None if args.baseline == "-" else Path(args.baseline)
        if not shot_names(args.shots):
            print(f"no shots in {args.shots}", file=sys.stderr)
            return 2
        results = compare(baseline, args.shots, args.report, args.tolerance, args.threshold, args.ignore_top)
        review = [shot for shot in results if shot.needs_review]
        for shot in review:
            print(f"{shot.status}\t{shot.name}\t{shot.ratio:.3%}")
        small = sum(1 for shot in results if shot.status == SMALL)
        print(f"{len(review)} to review, {small} within the threshold, {len(results) - len(review) - small} unchanged")
        return 1 if review else 0
    if args.command == "grid":
        for path in grid(args.report, args.out, args.per_image):
            print(path)
        return 0
    if args.command == "store":
        meta = dict(item.split("=", 1) for item in args.meta)
        try:
            print(store_version(args.shots, args.store, args.keep, meta))
        except ValueError as error:
            print(error, file=sys.stderr)
            return 2
        return 0
    found = versions(args.store)
    if not found:
        return 1
    print(found[-1])
    return 0


if __name__ == "__main__":
    sys.exit(main())
