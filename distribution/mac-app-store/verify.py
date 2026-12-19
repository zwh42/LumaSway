#!/usr/bin/env python3
"""Verify the archive or the distribution-signed app extracted from a Mac App Store PKG."""
import plistlib
from pathlib import Path
import stat
import subprocess
import sys
import tempfile

SOURCE = Path(__file__).resolve().parent


def check(ok, label):
    if not ok:
        raise SystemExit(f"Store verification failed: {label}")


def run(*args):
    return subprocess.check_output(args, stderr=subprocess.PIPE)


def verify_permissions(entries):
    # The build user owns extracted files. Check the mode installed for other
    # users instead of asking whether the current process can read the file.
    failures = []
    for path, mode in entries:
        if stat.S_ISLNK(mode):
            continue
        required = 0o555 if stat.S_ISDIR(mode) or path.endswith("/Contents/MacOS/LumaSway") else 0o444
        if mode & required != required:
            failures.append(f"{stat.S_IMODE(mode):04o} {path}")
    check(not failures, "ITMS-90255: insufficient installed permissions\n" + "\n".join(failures))


def app_modes(path):
    mode = path.lstat().st_mode
    yield str(path), mode
    if stat.S_ISDIR(mode):
        for child in path.iterdir():
            yield from app_modes(child)


def installer_modes(bom):
    # The installer bill of materials also includes metadata entries that
    # pkgutil merges into files when expanding the payload.
    for line in run("lsbom", "-p", "mf", bom).decode().splitlines():
        mode, path = line.split("\t", 1)
        if path != ".":
            yield path, int(mode, 8)


def verify(app, bundle, version, number, distribution):
    contents = app / "Contents"
    resources = contents / "Resources"
    exe = contents / "MacOS/LumaSway"
    verify_permissions(app_modes(app))
    run("codesign", "--verify", "--deep", "--strict", app)
    attrs = plistlib.loads((contents / "Info.plist").read_bytes())
    expected = dict(CFBundleIdentifier=bundle, CFBundleVersion=number, CFBundleShortVersionString=version,
                    CFBundleSupportedPlatforms=["MacOSX"], LSMinimumSystemVersion="15.0",
                    LSApplicationCategoryType="public.app-category.photography", CFBundleIconFile="AppIcon.icns")
    for key, value in expected.items():
        check(attrs.get(key) == value, key)
    check(attrs.get("ITSAppUsesNonExemptEncryption") is False, "encryption declaration")
    entitlements = plistlib.loads(run("codesign", "-d", "--entitlements", "-", "--xml", app))
    for key, value in plistlib.loads((SOURCE / "LumaSway.entitlements").read_bytes()).items():
        check(entitlements.get(key) == value, key)
    allowed = {"com.apple.security.app-sandbox", "com.apple.security.files.user-selected.read-write",
               "com.apple.security.files.bookmarks.app-scope", "com.apple.application-identifier",
               "com.apple.developer.team-identifier", "beta-reports-active"}
    check(not (entitlements.keys() - allowed), str(entitlements.keys() - allowed))
    check(not (contents / "Helpers").exists(), "bundled command line tools")
    check(run("lipo", "-archs", exe).strip() == b"arm64", "Apple silicon")
    binary = exe.read_bytes()
    for marker in (b"rustls::", b"rustls-", b"ring_core_", b"ureq::", b"/ureq-"):
        check(marker not in binary, f"unexpected transport code {marker!r}")
    for name in ("AppIcon.icns", "rainy-street.jpg", "THIRD_PARTY_NOTICES", "LICENSE", "LICENSES/lightcraft/NOTICE",
                 "en.lproj/InfoPlist.strings", "zh-Hans.lproj/InfoPlist.strings"):
        check((resources / name).stat().st_size > 0, name)
    for lang in ("en", "zh-Hans"):
        name = f"PrivacyPolicy-{lang}.txt"
        check((resources / name).read_bytes() == (SOURCE / name).read_bytes(), name)
    manifest = "PrivacyInfo.xcprivacy"
    check(plistlib.loads((resources / manifest).read_bytes()) == plistlib.loads((SOURCE / manifest).read_bytes()), manifest)
    if distribution:
        details = subprocess.check_output(["codesign", "-dvvv", app], stderr=subprocess.STDOUT)
        check(b"Authority=Apple Distribution:" in details or b"Authority=3rd Party Mac Developer Application:" in details,
              "Mac App Store application signature")
    print(f"Verified {bundle} {version} ({number}), permissions, arm64, sandbox, selected files, no network, privacy and licenses.")


if __name__ == "__main__":
    artifact = Path(sys.argv[1]).resolve()
    if artifact.suffix == ".pkg":
        signature = run("pkgutil", "--check-signature", artifact)
        check(b"3rd Party Mac Developer Installer:" in signature or b"Mac Installer Distribution:" in signature,
              "Mac App Store installer signature")
        with tempfile.TemporaryDirectory() as temp:
            run("pkgutil", "--expand-full", artifact, Path(temp) / "expanded")
            boms = list(Path(temp).rglob("*.pkg/Bom"))
            check(boms, "missing installer bill of materials")
            for bom in boms:
                verify_permissions(installer_modes(bom))
            apps = list(Path(temp).rglob("*.app"))
            check(len(apps) == 1, "single installed app")
            verify(apps[0], *sys.argv[2:], distribution=True)
    else:
        verify(artifact, *sys.argv[2:], distribution=False)
