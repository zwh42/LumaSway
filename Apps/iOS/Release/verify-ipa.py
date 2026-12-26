#!/usr/bin/env python3
"""Verify a distribution IPA and extract its public signing certificate for filing."""
import argparse
from hashlib import sha1, sha256
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
from urllib.parse import urlsplit

POLICY_LOCALES = ("en", "zh-Hans")


def verify_production_site(app, info, site):
    site_info = json.loads((site / "health.json").read_bytes())
    if (not isinstance(site_info, dict) or site_info.get("app") != info["CFBundleIdentifier"] or
            site_info.get("draft") is not False or not site_info.get("host")):
        raise ValueError("Expected a production support site for this app.")

    support_setting = info.get("LumaSwaySupportURL")
    support_url = urlsplit(support_setting if isinstance(support_setting, str) else "")
    base_path = site_info.get("basePath", "")
    support_pages = {f"{base_path}/support-{locale}.html" for locale in POLICY_LOCALES}
    if site_info["host"] == "beyondthisday.cc" and base_path == "/lumasway":
        support_pages.update({"/lumasway/support/", "/en/lumasway/support/"})
    if (support_url.scheme != "https" or support_url.hostname != site_info["host"] or
            support_url.port not in (None, 443) or support_url.username is not None or
            support_url.password is not None or support_url.query or support_url.fragment or
            support_url.path not in ({base_path, f"{base_path}/"} | support_pages)):
        raise ValueError("The signed app’s support URL must point to the production site.")

    filing_number = site_info.get("appFilingNumber")
    if not isinstance(filing_number, str) or info.get("LumaSwayAppFilingNumber", "") != filing_number:
        raise ValueError("The app filing number differs between the signed app and production site.")

    bundled_digests = {
        locale: sha256((app / f"PrivacyPolicy-{locale}.txt").read_bytes()).hexdigest() for locale in POLICY_LOCALES
    }
    if site_info.get("privacyPolicySha256") != bundled_digests:
        raise ValueError("The signed privacy policies differ from the production site sources.")
    for name in ("index.html", *(f"{section}-{locale}.html"
                                  for section in ("support", "privacy") for locale in POLICY_LOCALES)):
        if not (site / name).is_file():
            raise ValueError(f"The production site is missing {name}.")


def verify(ipa, output, production_site=None):
    with tempfile.TemporaryDirectory(prefix="lumasway-ipa-") as temp:
        root = Path(temp)
        subprocess.run(["ditto", "-x", "-k", str(ipa.resolve()), str(root)], check=True)
        app, = (root / "Payload").glob("*.app")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
        signing = subprocess.run(["codesign", "-d", "--verbose=4", "--xml", "--entitlements", "-", str(app)],
                                 capture_output=True, check=True)
        if b"Authority=Apple Distribution:" not in signing.stderr:
            raise ValueError("The IPA needs an Apple Distribution signature.")
        entitlements = plistlib.loads(signing.stdout)
        if entitlements.get("get-task-allow", False):
            raise ValueError("The IPA lacks distribution entitlements.")
        info = plistlib.loads((app / "Info.plist").read_bytes())
        if info["CFBundleIdentifier"] != "com.lumasway.ios" or info["UIDeviceFamily"] != [1]:
            raise ValueError("Expected the LumaSway iPhone app.")
        for name in ("PrivacyInfo.xcprivacy", *(f"PrivacyPolicy-{locale}.txt" for locale in POLICY_LOCALES)):
            if not (app / name).is_file():
                raise ValueError(f"The IPA is missing {name}.")

        subprocess.run(["codesign", "-d", "--extract-certificates", str(app)], cwd=root,
                       capture_output=True, check=True)
        certificate = root / "codesign0"
        certificate_bytes = certificate.read_bytes()
        profile = plistlib.loads(subprocess.check_output([
            "security", "cms", "-D", "-i", str(app / "embedded.mobileprovision")
        ]))
        if ("ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices") or
                certificate_bytes not in profile["DeveloperCertificates"] or
                profile["Entitlements"]["application-identifier"] != entitlements["application-identifier"]):
            raise ValueError("Expected a matching App Store provisioning profile.")
        if production_site is not None:
            verify_production_site(app, info, production_site)
            print("Production support, filing, and privacy match the signed IPA.")
        output.mkdir(parents=True, exist_ok=True)
        (output / "distribution-certificate.cer").write_bytes(certificate_bytes)
        for name, flags in [
            ("distribution-certificate-sha1.txt", ["-fingerprint", "-sha1"]),
            ("distribution-certificate-public-key.pem", ["-pubkey"]),
            ("distribution-certificate-validity.txt", ["-dates"]),
        ]:
            data = subprocess.check_output(["openssl", "x509", "-inform", "DER", "-in", str(certificate), "-noout", *flags])
            (output / name).write_bytes(data)
        print(f'{info["CFBundleIdentifier"]} {info["CFBundleShortVersionString"]} ({info["CFBundleVersion"]})')
        print(f'SDK {info["DTSDKName"]}, minimum iOS {info["MinimumOSVersion"]}, iPhone')
        digest = sha256()
        with ipa.open("rb") as file:
            for chunk in iter(lambda: file.read(1024 * 1024), b""):
                digest.update(chunk)
        ipa_digest = digest.hexdigest()
        print(f"IPA SHA-256 {ipa_digest}")
        filing_features = {
            "platform": "iOS",
            "bundleIdentifier": info["CFBundleIdentifier"],
            "version": info["CFBundleShortVersionString"],
            "build": info["CFBundleVersion"],
            "ipaSha256": ipa_digest,
            "certificateSha1Hex": sha1(certificate_bytes, usedforsecurity=False).hexdigest().upper(),
            "certificatePublicKeyFile": "distribution-certificate-public-key.pem",
            "certificateValidityFile": "distribution-certificate-validity.txt",
        }
        (output / "china-app-features.json").write_text(
            json.dumps(filing_features, indent=2) + "\n", encoding="utf-8"
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--production-site", type=Path, help="A production support site built with site/build.py")
    args = parser.parse_args()
    try:
        verify(args.ipa, args.output, args.production_site)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
