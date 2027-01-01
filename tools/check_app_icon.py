#!/usr/bin/env python3
"""Check, or set, that the app's primary icon is the icon the portal makes Default on iOS.

The primary icon, ASSETCATALOG_COMPILER_APPICON_NAME, is the one the App Store shows. The app's
Default choice shows the first icon of the portal's order this build ships
(GET /v4/app-home, swift/TigerDuck/App/AppIconSwitch.swift), so the two must name the same
icon of swift/AppIcons/.

    tools/run_python.sh tools/check_app_icon.py            # fails when they differ
    tools/run_python.sh tools/check_app_icon.py --write    # sets the primary icon to the portal's Default
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PBXPROJ = ROOT / "swift" / "TigerDuck.xcodeproj" / "project.pbxproj"
ICONS = ROOT / "swift" / "AppIcons"
APP_HOME = "https://api.tigerduck.app/v4/app-home"


def flat_icons(icons: Path = ICONS) -> set[str]:
    return {path.stem for path in icons.glob("Flat.xcassets/*.appiconset")}


def shipped_icons(icons: Path = ICONS) -> set[str]:
    return {path.stem for path in icons.glob("*.icon")} | flat_icons(icons)


APPICON_NAME = re.compile(r"^(\s*ASSETCATALOG_COMPILER_APPICON_NAME = )\"?([^\";]+)\"?;", re.MULTILINE)


def primary_icons(pbxproj: str, shipped: set[str]) -> set[str]:
    """The primary icon of every target whose primary is one of the shipped icons."""
    return {match.group(2) for match in APPICON_NAME.finditer(pbxproj) if match.group(2) in shipped}


def set_primary(pbxproj: str, shipped: set[str], icon: str) -> str:
    """Names `icon` wherever a target's primary is one of the shipped icons; other targets keep theirs."""
    return APPICON_NAME.sub(lambda m: f"{m.group(1)}{icon};" if m.group(2) in shipped else m.group(0), pbxproj)


def marketing_version(pbxproj: str) -> str:
    match = re.search(r"^\s*MARKETING_VERSION = ([^;]+);", pbxproj, re.MULTILINE)
    if not match:
        raise SystemExit(f"no MARKETING_VERSION in {PBXPROJ}")
    return match.group(1).strip()


def default_icon(order: list[str], shipped: set[str], primary: str, flat: set[str] = frozenset()) -> str:
    icon = next((name for name in order if name in shipped), primary)
    if icon in flat:
        raise SystemExit(
            f"error: the portal makes {icon} Default, a flat picture, which a Mac build cannot have as its icon: "
            f"move {icon}.icon from swift/AppIconSources to swift/AppIcons and run "
            "uv run tools/generate_app_icon_previews.py, or change the order on the portal"
        )
    return icon


def fetch_order(app_version: str) -> list[str]:
    query = urllib.parse.urlencode({"platform": "ios", "app_version": app_version})
    # The API's edge refuses urllib's default User-Agent.
    headers = {"Accept": "application/json", "User-Agent": "tigerduck-check-app-icon"}
    request = urllib.request.Request(f"{APP_HOME}?{query}", headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            body = json.load(response)
    except (OSError, ValueError) as error:
        raise SystemExit(f"error: could not read the portal's icon order from {APP_HOME}: {error}") from None
    order = body.get("icon_order") if isinstance(body, dict) else None
    if not isinstance(order, list) or not all(isinstance(name, str) for name in order):
        raise SystemExit(f"error: {APP_HOME} answered without an icon_order list")
    return order


def check(pbxproj: str, shipped: set[str], order: list[str], flat: set[str] = frozenset()) -> list[str]:
    primaries = primary_icons(pbxproj, shipped)
    if len(primaries) != 1:
        return [f"expected one primary icon from swift/AppIcons/, found {sorted(primaries) or 'none'}"]
    primary = primaries.pop()
    default = default_icon(order, shipped, primary, flat)
    if default == primary:
        return []
    return [
        f"the primary icon is {primary}, but the portal's iOS icon order {order} makes {default} Default: "
        "run tools/run_python.sh tools/check_app_icon.py --write, or change the order on the portal"
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--write", action="store_true", help="set the primary icon to the portal's iOS Default")
    args = parser.parse_args()
    pbxproj = PBXPROJ.read_text(encoding="utf-8")
    shipped, flat = shipped_icons(), flat_icons()
    order = fetch_order(marketing_version(pbxproj))
    primaries = primary_icons(pbxproj, shipped)
    if args.write and len(primaries) == 1:
        primary = next(iter(primaries))
        default = default_icon(order, shipped, primary, flat)
        if default != primary:
            PBXPROJ.write_text(set_primary(pbxproj, shipped, default), encoding="utf-8")
            print(f"set the primary icon from {primary} to {default}, the portal's iOS Default ({order})")
            return 0
    problems = check(pbxproj, shipped, order, flat)
    for problem in problems:
        print(f"error: {problem}", file=sys.stderr)
    if not problems:
        print(f"OK: the primary icon is the portal's iOS Default ({order})")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
