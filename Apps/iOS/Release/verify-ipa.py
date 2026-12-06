#!/usr/bin/env python3
"""Verify a distribution IPA and extract its public signing certificate for filing."""
import argparse
from hashlib import sha256
from pathlib import Path
import plistlib
import subprocess
import tempfile


def verify(ipa, output):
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
        for name in ("PrivacyInfo.xcprivacy", "PrivacyPolicy-en.txt", "PrivacyPolicy-zh-Hans.txt"):
            if not (app / name).is_file():
                raise ValueError(f"The IPA is missing {name}.")

        subprocess.run(["codesign", "-d", "--extract-certificates", str(app)], cwd=root,
                       capture_output=True, check=True)
        certificate = root / "codesign0"
        profile = plistlib.loads(subprocess.check_output([
            "security", "cms", "-D", "-i", str(app / "embedded.mobileprovision")
        ]))
        if ("ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices") or
                certificate.read_bytes() not in profile["DeveloperCertificates"] or
                profile["Entitlements"]["application-identifier"] != entitlements["application-identifier"]):
            raise ValueError("Expected a matching App Store provisioning profile.")
        output.mkdir(parents=True, exist_ok=True)
        (output / "distribution-certificate.cer").write_bytes(certificate.read_bytes())
        for name, flags in [
            ("distribution-certificate-sha1.txt", ["-fingerprint", "-sha1"]),
            ("distribution-certificate-public-key.pem", ["-pubkey"]),
        ]:
            data = subprocess.check_output(["openssl", "x509", "-inform", "DER", "-in", str(certificate), "-noout", *flags])
            (output / name).write_bytes(data)
        print(f'{info["CFBundleIdentifier"]} {info["CFBundleShortVersionString"]} ({info["CFBundleVersion"]})')
        print(f'SDK {info["DTSDKName"]}, minimum iOS {info["MinimumOSVersion"]}, iPhone')
        digest = sha256()
        with ipa.open("rb") as file:
            for chunk in iter(lambda: file.read(1024 * 1024), b""):
                digest.update(chunk)
        print(f"IPA SHA-256 {digest.hexdigest()}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        verify(args.ipa, args.output)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
