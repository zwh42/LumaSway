#!/usr/bin/env python3
"""Send fixture photos to a physical iPhone running the camera LAN XCTest."""

import argparse
import ftplib
from hashlib import sha256
import json
import subprocess
import tempfile
import time
import uuid
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
JPEG = ROOT / "docs/planning/ios-prototype/rainy-street.jpg"


class CameraSender(ftplib.FTP):
    extended_data = False

    def makepasv(self):
        if self.extended_data:
            return ftplib.parse229(self.sendcmd("EPSV"), self.sock.getpeername())
        self.trust_server_pasv_ipv4_address = True
        return super().makepasv()

    def sendport(self, host, port):
        if self.extended_data:
            return self.sendeprt(host, port)
        return super().sendport(host, port)


def store(sender, path, name):
    start = time.monotonic()
    sent = 0
    next_report = 4 * 1024 * 1024

    def report(block):
        nonlocal sent, next_report
        sent += len(block)
        if sent >= next_report:
            print(f"{name}: {sent // (1024 * 1024)} MiB sent in {time.monotonic() - start:.1f}s", flush=True)
            next_report += 4 * 1024 * 1024

    with path.open("rb") as photo:
        sender.storbinary(f"STOR {name}", photo, blocksize=128 * 1024, callback=report)
    return time.monotonic() - start


def read_session(device, ticket):
    with tempfile.TemporaryDirectory() as directory:
        session = Path(directory) / "session.json"
        deadline = time.monotonic() + 150
        while time.monotonic() < deadline:
            result = subprocess.run(
                [
                    "xcrun", "devicectl", "device", "copy", "from", "--device", device,
                    "--domain-type", "appDataContainer", "--domain-identifier", "com.lumasway.ios",
                    "--source", f"tmp/camera-lan-{ticket}.json", "--destination", str(session),
                    "--timeout", "15", "--quiet",
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            if result.returncode == 0 and session.is_file():
                return json.loads(session.read_text(encoding="utf-8"))
            time.sleep(1)
        raise SystemExit("The iPhone did not provide a camera receiver session through Xcode’s device connection.")


def verify_raw_corpus(directory):
    manifest = json.loads((ROOT / "fixtures/raw-corpus.json").read_text(encoding="utf-8"))
    photos = []
    for sample in manifest["samples"]:
        path = directory / sample["filename"]
        with path.open("rb") as source:
            if sha256(source.read()).hexdigest() != sample["sha256"]:
                raise ValueError(f"RAW fixture differs from the pinned SHA-256: {path.name}")
        photos.append((path, path.name, True))
    return photos


def send_photos(session, photos, abort_partial, active=False):
    stage = "connect to the iPhone"
    try:
        with CameraSender() as sender:
            sender.connect(session["host"], session["port"], timeout=12)
            stage = "authenticate with the temporary session"
            sender.login("camera", session["password"])
            sender.set_pasv(not active)
            sender.voidcmd("TYPE I")
            if abort_partial:
                stage = "open the data connection for the partial JPEG"
                with sender.transfercmd("STOR CAMERA_QA_INTERRUPTED.JPG") as partial:
                    stage = "send the partial JPEG"
                    partial.sendall(b"\xff\xd8 partial transfer")
                    stage = "abort the partial JPEG"
                    sender.voidcmd("ABOR")
                print(f"{'PORT' if active else 'PASV'} partial JPEG canceled", flush=True)
            # Allow thumbnail processing after EOF without loosening data socket timeouts.
            sender.sock.settimeout(45)
            for path, name, extended in photos:
                stage = f"send {name}"
                sender.extended_data = extended
                elapsed = store(sender, path, name)
                command = ("PORT", "EPRT")[extended] if active else ("PASV", "EPSV")[extended]
                print(f"{command} {name} received in {elapsed:.1f}s", flush=True)
            stage = "close the camera session"
            sender.quit()
    except ftplib.all_errors as error:
        reply = str(error).split(" ", 1)[0]
        detail = f"FTP {reply}" if len(reply) == 3 and reply.isdecimal() else type(error).__name__
        raise SystemExit(f"Could not {stage} ({detail}).") from None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="CoreDevice identifier or iPhone UDID")
    parser.add_argument("--ticket", required=True, type=uuid.UUID, help="Same UUID as the XCTest ticket")
    parser.add_argument("--active", action="store_true", help="Send using PORT and EPRT instead of PASV and EPSV")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--raw", type=Path, help="Pinned Sony α7C II ARW fixture")
    source.add_argument("--raw-corpus", type=Path, help="Directory of pinned fixtures for device staging")
    args = parser.parse_args()
    if args.raw is not None and not args.raw.is_file():
        parser.error("the RAW fixture must be a readable file")
    if args.raw_corpus is not None:
        try:
            photos = verify_raw_corpus(args.raw_corpus)
        except (OSError, ValueError) as error:
            parser.error(str(error))
    else:
        photos = [(JPEG, "CAMERA_QA.JPG", False), (args.raw, "CAMERA_QA.ARW", True)]
    send_photos(read_session(args.device, str(args.ticket).upper()), photos,
                abort_partial=args.raw is not None, active=args.active)


if __name__ == "__main__":
    main()
