#!/usr/bin/env python3
"""Verify a running LumaSway site and its primary store URLs."""
import argparse
import json
from urllib.parse import urlsplit
from urllib.request import urlopen


def check(url, draft):
    parsed = urlsplit(url)
    if parsed.path not in ("", "/") or parsed.query or parsed.fragment:
        raise ValueError("Provide the site origin.")
    if draft:
        if parsed.scheme != "http" or parsed.hostname not in ("127.0.0.1", "localhost"):
            raise ValueError("Verify a draft over a local listener or SSH tunnel.")
    elif parsed.scheme != "https":
        raise ValueError("Use the staging hostname with valid public HTTPS.")
    for path in ("/health.json", "/", "/privacy-en.html", "/privacy-zh-Hans.html", "/support-en.html",
                 "/support-zh-Hans.html", "/favicon.png"):
        with urlopen(url.rstrip("/") + path, timeout=12) as response:
            if response.status != 200 or urlsplit(response.url).netloc != parsed.netloc:
                raise ValueError(f"Unexpected status or redirect at {path}.")
            if path == "/favicon.png":
                if response.headers.get_content_type() != "image/png" or response.read(8) != b"\x89PNG\r\n\x1a\n":
                    raise ValueError("Invalid favicon.")
                print(f"200 {path}")
                continue
            body = response.read().decode("utf-8")
        if path == "/health.json":
            health = json.loads(body)
            if health.get("app") != "com.lumasway.ios" or health.get("draft") is not draft:
                raise ValueError("Unexpected site identity or deployment mode.")
            if not draft and health.get("host") != parsed.hostname:
                raise ValueError("Unexpected production hostname.")
        elif ("<aside data-draft>" in body) != draft:
            raise ValueError(f"Unexpected draft marker at {path}.")
        elif not draft and path != "/" and "mailto:" not in body:
            raise ValueError(f"Missing contact at {path}.")
        if (not draft and path.startswith("/support-") and
                ('href="tel:' not in body or "data-support-address" not in body)):
            raise ValueError(f"Missing support address or telephone at {path}.")
        print(f"200 {path}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("origin")
    parser.add_argument("--draft", action="store_true")
    args = parser.parse_args()
    try:
        check(args.origin, args.draft)
    except (OSError, ValueError) as error:
        parser.error(str(error))
