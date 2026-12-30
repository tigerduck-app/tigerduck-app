#!/usr/bin/env python3
"""Keep the list of localization keys each extension and the Watch app ship.

build_apple_lproj.sh copies only a target's listed keys into its bundle, instead of all of the
app's. A list in tools/localization/extension-keys/ holds every translated key that is a string
literal in the Swift files the target compiles, TigerDuckCore's included. After a change to those
files or to the targets:

    tools/run_python.sh tools/localization/extension_keys.py --write

Without --write it fails while a list is out of date (what CI runs). Either way it fails on a literal
that builds a key at run time, by interpolation, a format or concatenation, which no list can hold.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(TOOLS), str(TOOLS / "localization")]

import check_keys  # noqa: E402
import check_privacy_manifests as project  # noqa: E402

ROOT = TOOLS.parent
LISTS = ROOT / "tools" / "localization" / "extension-keys"
CORE = Path("swift") / "Packages" / "TigerDuckCore" / "Sources"
APP = "TigerDuck"
GAP = re.compile(check_keys.INTERP + r"|%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:@|l{0,2}[dux]|[sf])")


def targets(root: Path = ROOT) -> dict[str, list[Path]]:
    """The Swift files of every shipping target but the app."""
    pbxproj = root / project.PROJECT
    objs = project.objects(pbxproj.read_text(encoding="utf-8"))
    core = sorted((root / CORE).rglob("*.swift"))
    found = {}
    for target_id, body in objs.items():
        name = project.field(body, "name")
        if (project.field(body, "isa") != "PBXNativeTarget" or name == APP
                or project.field(body, "productType") not in project.SHIPPING):
            continue
        files = project.target_files(objs, target_id, pbxproj.parent.parent)
        found[name] = [path for path in files if path.suffix == ".swift"] + core
    return found


def built_key(value: str) -> re.Pattern[str] | None:
    """What a literal with a gap in it could spell: an interpolation, a format, or an open `_` end."""
    parts = GAP.split(value.strip())
    if not re.fullmatch(r"(?=.*_)(?=.*[a-z])[a-z0-9_]+", "".join(parts)):
        return None
    parts = [""] * parts[0].startswith("_") + parts + [""] * parts[-1].endswith("_")
    return re.compile(".+".join(parts)) if len(parts) > 1 else None


def used_keys(files: list[Path], translated: set[str], root: Path = ROOT) -> tuple[set[str], list[str]]:
    """The translated keys among the files' literals, and the literals that build one at run time."""
    keys, built = set(), []
    for path in files:
        text = path.read_text(encoding="utf-8")
        for start, end, value, _ in check_keys.mask(text)[1]:
            if value in translated:
                keys.add(value)
            elif (key := built_key(value)) and any(map(key.fullmatch, translated)):
                line = text.count("\n", 0, start) + 1
                built.append(f"{path.relative_to(root)}:{line}: {text[start:end]} builds a key at run time")
    return keys, built


def listing(keys: set[str]) -> str:
    return "".join(f"{key}\n" for key in sorted(keys))


def problems(root: Path = ROOT, lists: Path = LISTS, translated: set[str] | None = None, write: bool = False) -> list[str]:
    translated = check_keys.translated_keys() if translated is None else translated
    found, wanted = [], {}
    for name, files in targets(root).items():
        keys, built = used_keys(files, translated, root)
        found += built
        wanted[lists / f"{name}.txt"] = listing(keys)
    if not wanted:
        return [f"found no extension in {project.PROJECT}; the parser no longer matches its format"]
    if write:
        for path in set(lists.glob("*.txt")) - wanted.keys():
            path.unlink()
        for path, text in wanted.items():
            path.write_text(text, encoding="utf-8")
    for path in sorted(wanted.keys() | set(lists.glob("*.txt"))):
        if not path.exists() or path.read_text(encoding="utf-8") != wanted.get(path):
            found.append(f"{path.name}: out of date; run `tools/run_python.sh tools/localization/extension_keys.py --write`")
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--write", action="store_true", help="rewrite the lists")
    found = problems(write=parser.parse_args().write)
    for problem in found:
        print(f"error: {problem}", file=sys.stderr)
    if not found:
        counts = ", ".join(f"{p.stem} {len(p.read_text(encoding='utf-8').split())}" for p in sorted(LISTS.glob("*.txt")))
        print(f"OK keys per bundle: {counts}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
