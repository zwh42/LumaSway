#!/usr/bin/env python3
"""Verify LumaSway repository invariants: UPSTREAM.lock.json hashes, doc links, and ref links."""

import hashlib
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def verify_upstream_lock() -> list[str]:
    errors = []
    lock_path = ROOT / "ThirdParty" / "UPSTREAM.lock.json"
    lock = json.loads(lock_path.read_text(encoding="utf-8"))
    checked = 0
    for src in lock.get("sources", []):
        for entry in src.get("files", []):
            lp = entry.get("localPath")
            if lp:
                full = ROOT / lp
                if not full.exists():
                    errors.append(f"missing archived file: {lp}")
                    continue
                digest = hashlib.sha256(full.read_bytes()).hexdigest()
                if digest != entry.get("sha256"):
                    errors.append(f"sha256 mismatch for {lp}: got {digest}, expected {entry.get('sha256')}")
                else:
                    checked += 1
    for imp in lock.get("importedSourceFiles", []):
        lp = imp.get("localPath")
        if not lp or not (ROOT / lp).exists():
            errors.append(f"missing importedSourceFile: {lp}")
            continue
        checked += 1
    print(f"[ok] UPSTREAM.lock.json entries verified: {checked}")
    return errors


def verify_markdown_links() -> list[str]:
    errors = []
    md_files = (
        list(ROOT.glob("*.md"))
        + list((ROOT / "docs").rglob("*.md"))
        + list((ROOT / "ThirdParty").glob("*.md"))
        + list((ROOT / "skills").rglob("*.md"))
    )
    for md in md_files:
        txt = md.read_text(encoding="utf-8")
        for match in re.finditer(r"\[([^\]]+)\]\(([^)]+)\)", txt):
            target = match.group(2)
            if target.startswith(("http://", "https://", "mailto:")):
                continue
            if target.startswith("#"):
                anchor = target[1:]
                if f'id="{anchor}"' not in txt:
                    errors.append(f"{md.relative_to(ROOT)}: missing local anchor #{anchor}")
                continue
            path_part, _, anchor = target.partition("#")
            resolved = (md.parent / path_part).resolve()
            if not resolved.exists():
                errors.append(f"{md.relative_to(ROOT)}: broken relative link {target}")
            elif anchor:
                target_txt = resolved.read_text(encoding="utf-8")
                if f'id="{anchor}"' not in target_txt:
                    errors.append(f"{md.relative_to(ROOT)}: missing remote anchor {target}")
    plan = (ROOT / "docs" / "planning" / "project-plan.zh-CN.md").read_text(encoding="utf-8")
    used = set(re.findall(r"\[(S\d+)\]", plan))
    defined = set(re.findall(r"^\[(S\d+)\]:", plan, re.M))
    if used - defined:
        errors.append(f"project-plan.zh-CN.md undefined refs: {sorted(used - defined)}")
    if defined - used:
        errors.append(f"project-plan.zh-CN.md unused refs: {sorted(defined - used)}")
    print(f"[ok] Markdown files checked: {len(md_files)}, plan refs: {len(defined)}")
    return errors


from verify_provider_catalog import verify_catalog


def main() -> int:
    catalog_errors, catalog_warnings = verify_catalog(check_live=False)
    for warning in catalog_warnings:
        print(f"[WARN] {warning}", file=sys.stderr)
    errors = verify_upstream_lock() + verify_markdown_links() + catalog_errors
    if errors:
        for err in errors:
            print(f"[FAIL] {err}", file=sys.stderr)
        return 1
    print("[PASS] All repository provenance, provider catalog, and documentation checks succeeded.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
