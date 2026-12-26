#!/usr/bin/env python3
"""Check Cargo dependency direction, Apple source ownership and the C export inventory."""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = {"lumasway-color", "lumasway-contract"}
IMAGE = BASE | {"lumasway-imaging"}
PROJECT = IMAGE | {"lumasway-store"}
ADAPTER = PROJECT | {"lumasway-app", "lumasway-ai"}

# Allowed direct workspace dependencies, including optional, build and target-specific edges.
ALLOWED = {
    "lumasway-contract": set(),
    "lumasway-color": set(),
    "lumasway-imaging": BASE,
    "lumasway-store": IMAGE,
    "lumasway-ai": PROJECT,
    "lumasway-app": PROJECT,
    "lumasway-cli": ADAPTER,
    "lumasway-ffi": ADAPTER,
}


def check_packages(packages: list[dict]) -> list[str]:
    errors = []
    names = {pkg["name"] for pkg in packages}
    for missing in sorted(ALLOWED.keys() - names):
        errors.append(f"missing workspace member {missing}")
    for pkg in packages:
        name = pkg["name"]
        if name not in ALLOWED:
            errors.append(f"assign a layer to new workspace member {name}")
            continue
        for dep in pkg["dependencies"]:
            target = dep["name"]  # Cargo preserves the real name under rename.
            if target in names or target.startswith("lumasway-") or dep.get("path"):
                if target not in ALLOWED[name]:
                    errors.append(f"forbidden dependency {name} -> {target}")
            if name in BASE | {"lumasway-app"} and dep.get("target"):
                errors.append(f"{name} cannot select {target} by platform")
    return errors


def check_apple() -> list[str]:
    errors = []
    shared = ROOT / "Apps/Apple/Shared"
    mac = ROOT / "Apps/Mac/Sources/LumaSwayCore"
    link = mac / "Shared"
    if not shared.is_dir() or not link.is_symlink() or link.resolve() != shared:
        errors.append("SwiftPM Shared must point to Apps/Apple/Shared")
    for path, expected, forbidden in [
        ("Apps/iOS/project.yml", "../Apple/Shared", "../Mac/"),
        ("distribution/mac-app-store/project.yml", "../../Apps/Apple/Shared", "Apps/iOS/"),
    ]:
        config = (ROOT / path).read_text()
        if expected not in config or forbidden in config:
            errors.append(f"{path}: include the common Apple tree and keep app sources separate")
    for root in (shared, ROOT / "Apps/Mac/Sources", ROOT / "Apps/iOS/Sources"):
        for path in root.rglob("*.swift"):
            source = path.read_text()
            if "Bridge" not in path.parts and re.search(
                r"\bimport\s+CLumaSway\b|\blumasway_\w+\s*\(", source
            ):
                errors.append(f"{path.relative_to(ROOT)}: move C ABI calls into Bridge/")
    return errors


def check_abi() -> list[str]:
    ffi = ROOT / "crates/lumasway-ffi"
    header = ffi / "include/lumasway_ffi.h"
    shim = ROOT / "Apps/Mac/Sources/CLumaSway/include/lumasway_ffi.h"
    errors = []
    includes = re.findall(r'^#include\s+"([^"]+)"', shim.read_text(), re.M)
    if (len(includes) != 1 or (shim.parent / includes[0]).resolve() != header
            or re.search(r"\blumasway_\w+\s*\(", shim.read_text())):
        errors.append("the SwiftPM header must forward to the Rust header without declarations")
    declarations = set(re.findall(r"\b(lumasway_\w+)\s*\(", header.read_text()))
    exports = set()
    for path in (ffi / "src").rglob("*.rs"):
        exports.update(re.findall(r'pub\s+(?:unsafe\s+)?extern\s+"C"\s+fn\s+(lumasway_\w+)\s*\(', path.read_text()))
    for symbol in sorted(declarations ^ exports):
        missing = "header" if symbol in exports else "Rust"
        errors.append(f"C ABI symbol missing from {missing}: {symbol}")
    return errors


def verify_architecture() -> list[str]:
    try:
        output = subprocess.check_output(
            ["cargo", "metadata", "--locked", "--offline", "--no-deps", "--format-version", "1"],
            cwd=ROOT,
        )
    except (OSError, subprocess.CalledProcessError) as error:
        return [f"cannot inspect workspace: {error}"]
    packages = json.loads(output)["packages"]
    errors = check_packages(packages) + check_apple() + check_abi()
    if not errors:
        print(f"[ok] Architecture: {len(packages)} crates, Apple source ownership and C export names")
    return errors


if __name__ == "__main__":
    failures = verify_architecture()
    for failure in failures:
        print(f"[FAIL] {failure}", file=sys.stderr)
    raise SystemExit(bool(failures))
