#!/usr/bin/env python3
"""Download and verify CC0 RAW test samples declared in fixtures/raw-corpus.json."""

import argparse
import hashlib
import json
import pathlib
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "fixtures" / "raw-corpus.json"


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch and verify LumaSway CC0 RAW test corpus.")
    parser.add_argument("--out", type=pathlib.Path, default=ROOT / ".cache" / "raw-corpus")
    parser.add_argument("--tier", choices=["core", "extended", "all"], default="core")
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()

    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    samples = [
        s for s in manifest["samples"]
        if args.tier == "all" or s["tier"] == args.tier
    ]
    args.out.mkdir(parents=True, exist_ok=True)

    failures = 0
    for sample in samples:
        dest = args.out / sample["filename"]
        if dest.exists():
            digest = sha256_file(dest)
            if digest == sample["sha256"]:
                print(f"[ok] {sample['filename']} (cached, verified)")
                continue
            if args.verify_only:
                print(f"[FAIL] {sample['filename']} sha256 mismatch: {digest}", file=sys.stderr)
                failures += 1
                continue
            dest.unlink()
        if args.verify_only:
            print(f"[missing] {sample['filename']}", file=sys.stderr)
            failures += 1
            continue
        print(f"[download] {sample['filename']} <- {sample['url']}")
        tmp = dest.with_suffix(dest.suffix + ".part")
        urllib.request.urlretrieve(sample["url"], tmp)
        digest = sha256_file(tmp)
        if digest != sample["sha256"]:
            tmp.unlink(missing_ok=True)
            print(
                f"[FAIL] {sample['filename']} hash mismatch: got {digest}, expected {sample['sha256']}",
                file=sys.stderr,
            )
            failures += 1
            continue
        tmp.replace(dest)
        print(f"[ok] {sample['filename']} verified")

    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
