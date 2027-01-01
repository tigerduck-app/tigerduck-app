#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow", "resvg-py"]
# ///
"""Render the pictures the app needs from the Icon Composer documents of its icons.

A document in swift/AppIcons/ ships as it is and the system draws it in glass, at 1 to 5 MB each:
actool adds three finished 1024-pixel pictures of it. One in swift/AppIconSources/ ships as the
single picture this draws from its layers, in swift/AppIcons/Flat.xcassets/<name>.appiconset/,
at about 0.1 MB.

iOS gives an app no image of its own alternate icons, so the picker in Settings shows previews
rendered ahead of time with Xcode's ictool, in swift/AppIcons/Previews.xcassets/<name>Preview.imageset/:
a light and a dark PNG per glass icon, one PNG per flat one. tools/app-icon-previews.json keeps a
digest of each document as it was rendered.

After adding, changing or deleting a document (needs Xcode 26 or later, from `xcode-select -p` or
DEVELOPER_DIR):

    uv run tools/generate_app_icon_previews.py

Check that every document has current pictures, offline and without Xcode (what CI runs):

    tools/run_python.sh tools/generate_app_icon_previews.py --check
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

try:
    import resvg_py
    from PIL import Image
except ImportError:
    # Only the rendering needs them, not --check.
    resvg_py = Image = None

ROOT = Path(__file__).resolve().parents[1]
ICONS = ROOT / "swift" / "AppIcons"
DIGESTS = ROOT / "tools" / "app-icon-previews.json"
# The picker draws each icon 76 points wide; 3x covers every iPhone.
RENDER = ["--platform", "iOS", "--width", "76", "--height", "76", "--scale", "3"]
RENDITIONS = {"": "Default", "-dark": "Dark"}
CANVAS = 1024
# How far every layer is drawn past each side of the canvas.
BLEED = 80
XCODE_INFO = {"author": "xcode", "version": 1}


def catalog(icons: Path) -> Path:
    return icons / "Previews.xcassets"


def imageset(icons: Path, name: str) -> Path:
    return catalog(icons) / f"{name}Preview.imageset"


def sources(icons: Path) -> Path:
    return icons.with_name("AppIconSources")


def is_flat(icons: Path, document: Path) -> bool:
    return document.is_relative_to(sources(icons))


def appiconset(icons: Path, name: str) -> Path:
    return icons / "Flat.xcassets" / f"{name}.appiconset"


def documents(icons: Path) -> dict[str, Path]:
    found: dict[str, Path] = {}
    for path in sorted([*icons.rglob("*.icon"), *sources(icons).rglob("*.icon")]):
        if path.stem in found:
            sys.exit(f"error: {found[path.stem]} and {path} share the asset name {path.stem}")
        found[path.stem] = path
    return found


def digest(document: Path) -> str:
    sha = hashlib.sha256(" ".join(RENDER).encode())
    for file in sorted(p for p in document.rglob("*") if p.is_file() and p.name != ".DS_Store"):
        sha.update(file.relative_to(document).as_posix().encode() + b"\0")
        sha.update(file.read_bytes())
    return sha.hexdigest()


def xcode_json(value: object) -> str:
    """JSON as Xcode writes an asset catalog's Contents.json, so opening it in Xcode changes nothing."""
    return json.dumps(value, indent=2, separators=(",", " : "), sort_keys=True) + "\n"


def appiconset_contents(name: str) -> str:
    image = {"filename": f"{name}.png", "idiom": "universal", "platform": "ios", "size": f"{CANVAS}x{CANVAS}"}
    return xcode_json({"images": [image], "info": XCODE_INFO})


def imageset_contents(name: str, suffixes: list[str]) -> str:
    images = []
    for suffix in suffixes:
        image = {"filename": f"{name}{suffix}.png", "idiom": "universal", "platform": "ios"}
        if suffix:
            image["appearances"] = [{"appearance": "luminosity", "value": "dark"}]
        images.append(image)
    return xcode_json({"images": images, "info": XCODE_INFO})


def read_digests(path: Path) -> dict[str, str]:
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def pictures(icons: Path, name: str, document: Path) -> dict[Path, str]:
    """Each folder of pictures the document needs, with the Contents.json it holds."""
    if not is_flat(icons, document):
        return {imageset(icons, name): imageset_contents(name, list(RENDITIONS))}
    return {
        imageset(icons, name): imageset_contents(name, [""]),
        appiconset(icons, name): appiconset_contents(name),
    }


def complete(folder: Path, contents: str) -> bool:
    files = {image["filename"] for image in json.loads(contents)["images"]} | {"Contents.json"}
    return {p.name for p in folder.glob("*") if p.name != ".DS_Store"} == files


def problems(icons: Path = ICONS, digests: Path = DIGESTS) -> list[str]:
    docs = documents(icons)
    recorded = read_digests(digests)
    rendered = {p.name.removesuffix("Preview.imageset") for p in catalog(icons).glob("*Preview.imageset")}
    flat = {p.stem for p in icons.glob("Flat.xcassets/*.appiconset")}
    found = []
    for name in sorted(docs.keys() | recorded.keys() | rendered | flat):
        if name not in docs:
            found.append(f"{name}: previews, a picture or a digest of a document that is gone")
            continue
        needed = pictures(icons, name, docs[name])
        if not all(complete(folder, contents) for folder, contents in needed.items()):
            found.append(f"{name}: pictures missing or left over")
        elif name in flat and not is_flat(icons, docs[name]):
            found.append(f"{name}: a flat picture beside the glass icon of the same name")
        elif recorded.get(name) != digest(docs[name]) or any(
            (folder / "Contents.json").read_text(encoding="utf-8") != contents for folder, contents in needed.items()
        ):
            found.append(f"{name}: pictures older than {name}.icon")
    return found


def ictool() -> str:
    """Icon Composer's ictool; the one `xcrun` finds is the asset catalog compiler's, which cannot render."""
    developer = os.environ.get("DEVELOPER_DIR") or subprocess.run(
        ["xcode-select", "-p"], capture_output=True, text=True, check=True
    ).stdout.strip()
    tool = Path(developer).parent / "Applications" / "Icon Composer.app" / "Contents" / "Executables" / "ictool"
    if not tool.is_file():
        sys.exit(f"error: no ictool at {tool}; set DEVELOPER_DIR to Xcode 26 or later's Contents/Developer")
    return str(tool)


def flat_picture(document: Path) -> Image.Image:
    """The document's layers drawn over each other without glass, cut to the canvas, on white."""
    side = CANVAS + 2 * BLEED
    image = Image.new("RGBA", (side, side), "white")
    for group in reversed(json.loads((document / "icon.json").read_text(encoding="utf-8"))["groups"]):
        for layer in reversed(group["layers"]):
            svg = (document / "Assets" / layer["image-name"]).read_text(encoding="utf-8")
            drawn = Image.open(io.BytesIO(bytes(resvg_py.svg_to_bytes(svg_string=svg)))).convert("RGBA")
            if drawn.size != image.size:
                sys.exit(f"error: {layer['image-name']} of {document.name} is not {side} pixels wide and high")
            image.alpha_composite(drawn)
    return image.crop((BLEED, BLEED, BLEED + CANVAS, BLEED + CANVAS)).convert("RGB")


def wrapped(picture: Path, folder: Path) -> Path:
    """A document that shows the picture alone, for ictool to cut to the icon's shape."""
    document = folder / "picture.icon"
    (document / "Assets").mkdir(parents=True)
    shutil.copy(picture, document / "Assets" / "picture.png")
    layer = {"glass": False, "image-name": "picture.png", "name": "picture"}
    group = {"layers": [layer], "shadow": {"kind": "none", "opacity": 0.5}, "translucency": {"enabled": False, "value": 0.5}}
    value = {"fill": "system-light", "groups": [group], "supported-platforms": {"squares": "shared"}}
    (document / "icon.json").write_text(json.dumps(value), encoding="utf-8")
    return document


def render(tool: str, document: Path, output: Path, rendition: str) -> None:
    subprocess.run(
        [tool, str(document), "--export-image", "--output-file", str(output), "--rendition", rendition, *RENDER],
        check=True,
        stdout=subprocess.DEVNULL,
    )


def generate(icons: Path = ICONS, digests: Path = DIGESTS) -> None:
    if resvg_py is None:
        sys.exit("error: run this with `uv run`, which installs the packages it draws with")
    tool = ictool()
    docs = documents(icons)
    with tempfile.TemporaryDirectory() as folder:
        made = Path(folder) / "AppIcons"
        catalogs = [catalog(made), made / "Flat.xcassets"]
        for root in catalogs:
            root.mkdir(parents=True)
            (root / "Contents.json").write_text(xcode_json({"info": XCODE_INFO}), encoding="utf-8")
        for name, document in docs.items():
            for target, contents in pictures(icons, name, document).items():
                target = made / target.relative_to(icons)
                target.mkdir()
                (target / "Contents.json").write_text(contents, encoding="utf-8")
            if is_flat(icons, document):
                picture = appiconset(made, name) / f"{name}.png"
                flat_picture(document).save(picture, optimize=True)
                render(tool, wrapped(picture, Path(folder) / name), imageset(made, name) / f"{name}.png", "Default")
            else:
                for suffix, rendition in RENDITIONS.items():
                    render(tool, document, imageset(made, name) / f"{name}{suffix}.png", rendition)
            print(f"rendered {name}")
        for root in catalogs:
            shutil.rmtree(icons / root.name, ignore_errors=True)
            shutil.move(root, icons / root.name)
    digests.write_text(xcode_json({name: digest(doc) for name, doc in docs.items()}), encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--check", action="store_true", help="verify the committed previews, without Xcode")
    if not parser.parse_args().check:
        generate()
    found = problems()
    for problem in found:
        print(f"error: {problem}; run `uv run tools/generate_app_icon_previews.py`", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
