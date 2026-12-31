#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["imagequant", "pillow"]
# ///
"""Reduce the layer images in swift/AppIcons/ to 256 colors each, which does not show at the sizes
iOS draws an icon and takes a fifth off the app's asset catalog: actool also ships finished
1024-pixel pictures of every icon.

    uv run tools/reduce_icon_layers.py

A layer that has 256 colors or fewer is left alone. The images keep their color type, because the
backend's icon renderer tells a cut-out layer by its alpha channel.
"""

from pathlib import Path

import imagequant
from PIL import Image

ICONS = Path(__file__).resolve().parents[1] / "swift" / "AppIcons"
COLORS = 256


def reduced(image: Image.Image) -> Image.Image | None:
    """The image in 256 colors, or None when it has no more than that."""
    if image.mode not in ("RGB", "RGBA") or "transparency" in image.info:
        raise SystemExit(f"error: {image.filename} is not a plain RGB or RGBA image")
    if image.getcolors(COLORS):
        return None
    palette = imagequant.quantize_pil_image(image.convert("RGBA"), dithering_level=0.3, max_colors=COLORS)
    return palette.convert(image.mode)


def main() -> None:
    for path in sorted(ICONS.glob("*.icon/Assets/*.png")):
        with Image.open(path) as image:
            smaller, profile = reduced(image), image.info.get("icc_profile")
        if smaller:
            smaller.save(path, optimize=True, icc_profile=profile)
            print(f"reduced {path.relative_to(ICONS)}")


if __name__ == "__main__":
    main()
