#!/usr/bin/env python3
"""Verify and copy native screenshots exported from the StoreScreenshots suite."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import NamedTemporaryFile
from zipfile import ZipFile, ZipInfo

SIZES = {"1206x2622": "iphone-medium", "1320x2868": "iphone-large"}
LOCALES = ("en-US", "zh-Hans")
SHOTS = ("01-compare", "02-adjust", "03-gallery", "04-export", "05-agent", "06-camera")
LEGACY_SHOTS = ("01-adjust", "02-agent", "03-looks", "04-camera")


def verify_dimensions(source, size):
    dimensions = subprocess.check_output([
        "sips", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", str(source),
    ], text=True)
    properties = dict(re.findall(r"^\s+(pixelWidth|pixelHeight|hasAlpha): (\S+)", dimensions, re.M))
    width, height = size.split("x")
    if properties != {"pixelWidth": width, "pixelHeight": height, "hasAlpha": "no"}:
        raise ValueError(f"{source.name} requires {size} with no alpha channel, got {properties}.")


def prepare(raw, output, size, shots=SHOTS):
    manifest = json.loads((raw / "manifest.json").read_text(encoding="utf-8"))
    name = re.compile(rf"Store-({'|'.join(LOCALES)})-({'|'.join(shots)})_[^/]+\.png")
    found = {}
    for test in manifest:
        for entry in test["attachments"]:
            match = name.fullmatch(entry["suggestedHumanReadableName"])
            if not match:
                continue
            source = raw / Path(entry["exportedFileName"]).name
            key = match.groups()
            if key in found:
                raise ValueError(f"Duplicate screenshot {key}.")
            verify_dimensions(source, size)
            found[key] = source
    expected = {(locale, shot) for locale in LOCALES for shot in shots}
    if found.keys() != expected:
        raise ValueError(f"Missing screenshots {sorted(expected - found.keys())}.")
    for locale in LOCALES:
        folder = output / locale / SIZES[size]
        extra = [p.name for p in folder.glob("*") if p.suffix.lower() in (".png", ".jpg", ".jpeg")
                 and p.name not in {f"{shot}.png" for shot in shots}]
        if extra:
            raise ValueError(f"Choose a clean screenshot directory. Unexpected images in {folder}: {extra}")
    for (locale, shot), source in sorted(found.items()):
        destination = output / locale / SIZES[size] / f"{shot}.png"
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)
        print(destination)


def pack(screenshots, archive, shots=SHOTS):
    sources = []
    for locale in LOCALES:
        for size, group in SIZES.items():
            for shot in shots:
                relative = Path(locale) / group / f"{shot}.png"
                source = screenshots / relative
                if not source.is_file():
                    raise ValueError(f"Missing prepared screenshot {relative}.")
                verify_dimensions(source, size)
                sources.append((relative, source))

    archive.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=archive.parent, delete=False) as file:
        staging = Path(file.name)
    try:
        with ZipFile(staging, "w") as package:
            for relative, source in sources:
                entry = ZipInfo(relative.as_posix())
                entry.external_attr = 0o100644 << 16
                package.writestr(entry, source.read_bytes())
        staging.replace(archive)
    finally:
        staging.unlink(missing_ok=True)
    print(archive)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("size", choices=SIZES)
    parser.add_argument("--legacy", action="store_true", help="Read the four screenshots from releases before 0.1.6")
    parser.add_argument("--archive", type=Path, help="Recheck both prepared size groups and write the App Store ZIP")
    args = parser.parse_args()
    try:
        selection = LEGACY_SHOTS if args.legacy else SHOTS
        prepare(args.raw, args.output, args.size, selection)
        if args.archive:
            pack(args.output, args.archive, selection)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
