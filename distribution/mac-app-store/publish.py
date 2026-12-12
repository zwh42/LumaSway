#!/usr/bin/env python3
"""Check a signed Mac release against the prepared listing. Default is read-only."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def asc(*args):
    return json.loads(subprocess.check_output(["asc", *args, "--output", "json"]))


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_pending_uploads(app, version, build):
    # Export and validation can reserve an AWAITING_UPLOAD slot. An upload
    # committed to Apple may appear here minutes before it appears in builds.
    uploads = asc("builds", "uploads", "list", "--app", app, "--platform", "MAC_OS",
                  "--cf-bundle-short-version", version, "--cf-bundle-version", build, "--paginate")
    for upload in uploads["data"]:
        state = upload["attributes"]["state"]["state"]
        require(state == "AWAITING_UPLOAD",
                f"Apple already has upload {upload['id']} ({state}). Check processing before retrying.")


def check_screenshots(version_id):
    for locale in ("en-US", "zh-Hans"):
        result = asc("screenshots", "list", "--version", version_id, "--locale", locale)
        sets = [s for s in result["sets"] if s["set"]["attributes"]["screenshotDisplayType"] == "APP_DESKTOP"]
        require(len(sets) == 1, f"Expected one desktop screenshot set for {locale}")
        files = sorted((HERE / "screenshots" / locale).glob("*.png"))
        images = [s["attributes"] for s in sets[0]["screenshots"]]
        require(len(files) == len(images) and 1 <= len(files) <= 10, f"Check screenshot count for {locale}")
        for file, image in zip(files, images):
            require(image["assetDeliveryState"]["state"] == "COMPLETE", f"Apple is processing {image['fileName']}")
            require(image["fileName"] == file.name and image["sourceFileChecksum"] ==
                    hashlib.md5(file.read_bytes(), usedforsecurity=False).hexdigest(), f"Mismatch at {file}")
        print(f"{locale}: {len(images)} screenshots verified against Apple", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", type=int, required=True)
    parser.add_argument("--submit", action="store_true", help="Upload, wait for processing and submit for automatic release")
    opts = parser.parse_args()
    build = str(opts.build)
    version = opts.version
    pkg = ROOT / "target" / "mac-store" / f"{version}-{build}" / "export" / "LumaSway.pkg"
    app = asc("apps", "view", "--id", opts.app)["data"]
    bundle = app["attributes"]["bundleId"]
    subprocess.run([sys.executable, HERE / "verify.py", pkg, bundle, version, build], check=True)
    version_args = ["--app", opts.app, "--platform", "MAC_OS", "--version", version]
    draft = asc("versions", "get", *version_args)["data"]
    attrs = draft["attributes"]
    require(attrs["platform"] == "MAC_OS" and attrs["releaseType"] == "AFTER_APPROVAL" and
            attrs["appStoreState"] == "PREPARE_FOR_SUBMISSION", "Check Mac release settings and review state")
    subprocess.run([sys.executable, HERE / "prepare-listing.py", "--app", opts.app,
                    "--version", version, "--check"], check=True)
    check_screenshots(draft["id"])
    report = asc("review", "doctor", *version_args)
    other = [x["message"] for x in report.get("blockingChecks", []) if x["id"] != "build.required.missing"]
    require(not other, str(other))
    existing = asc("builds", "list", *version_args, "--build-number", build)["data"]
    if existing:
        require(len(existing) == 1 and existing[0]["attributes"]["processingState"] in ("VALID", "PROCESSING"),
                "Check existing build processing state before continuing")
        cmd = ["review", "submit", *version_args, "--build-id", existing[0]["id"], "--wait"]
    else:
        check_pending_uploads(opts.app, version, build)
        cmd = ["publish", "appstore", *version_args, "--pkg", str(pkg), "--build-number", build,
               "--wait", "--submit"]
    subprocess.run(["asc", *cmd, "--confirm" if opts.submit else "--dry-run"], check=True)
    if opts.submit:
        print(asc("versions", "get", *version_args)["data"]["attributes"]["appStoreState"])


if __name__ == "__main__":
    main()
