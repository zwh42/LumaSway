#!/usr/bin/env python3
"""Refresh a Mac-only draft from reviewed local copy. Never upload a build or submit."""
import argparse
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent


def asc(*args):
    result = subprocess.run(["asc", *args, "--output", "json"], stdout=subprocess.PIPE)
    if result.returncode:
        raise SystemExit(f"asc {args[0]} {args[1]} failed")
    return json.loads(result.stdout)["data"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True)
    parser.add_argument("--version", required=True)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true")
    mode.add_argument("--check", action="store_true", help="Fail if the draft differs")
    opts = parser.parse_args()
    version = asc("versions", "get", "--app", opts.app, "--version", opts.version, "--platform", "MAC_OS")
    attrs = version["attributes"]
    if attrs["platform"] != "MAC_OS" or attrs["appStoreState"] != "PREPARE_FOR_SUBMISSION":
        parser.error("Expected an editable Mac version")
    key = version["id"]
    flags = {"description": "--description", "keywords": "--keywords",
             "supportUrl": "--support-url", "promotionalText": "--promotional-text"}
    localizations = {x["attributes"]["locale"]: x for x in asc("localizations", "list", "--version", key)}
    for locale in ("en-US", "zh-Hans"):
        copy = json.loads((ROOT / "metadata" / f"{locale}.json").read_text())
        local = localizations[locale]
        if len(copy["description"]) > 4000 or len(copy["keywords"].encode()) > 100 or len(copy["promotionalText"]) > 170:
            parser.error(f"Check lengths for {locale}")
        changes = [k for k in flags if local["attributes"].get(k) != copy[k]]
        print(locale, local["id"], ", ".join(changes) or "matched")
        if opts.check and changes:
            parser.error(f"Verify the {locale} listing")
        if opts.apply and changes:
            row = asc("localizations", "update", "--id", local["id"],
                      *(item for k in changes for item in (flags[k], copy[k])))
            if any(row["attributes"].get(k) != copy[k] for k in flags):
                raise SystemExit("Review localization read-back")
    notes = (ROOT / "review-notes.txt").read_text().strip()
    detail = asc("review", "details-get", "--version-id", key)
    if not all(detail["attributes"].get(k) for k in ("contactFirstName","contactLastName","contactEmail","contactPhone")):
        parser.error("Missing reviewer contact information in App Store Connect")
    if detail["attributes"].get("notes") != notes or detail["attributes"].get("demoAccountRequired"):
        if opts.check:
            parser.error("Verify review notes and sign-in settings")
        print("Review notes need updating")
        if opts.apply:
            asc("review", "details-update", "--id", detail["id"], "--demo-account-required=false", "--notes", notes)
    else:
        print("Review notes matched")


if __name__ == "__main__":
    main()
