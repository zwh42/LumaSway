#!/usr/bin/env python3
"""Stage one immutable LumaSway site release and emit its Nginx configuration."""
import argparse
import errno
import hashlib
import json
from pathlib import Path
import re
import shutil
import tempfile

from build import HOST

FILES = ("index.html", "privacy-en.html", "privacy-zh-Hans.html", "support-en.html",
         "support-zh-Hans.html", "health.json", "favicon.png")


def stage(site, root, host, production):
    if not re.fullmatch(r"/[a-zA-Z0-9._/-]+", str(root)) or not root.is_absolute() or root.name != "lumasway":
        raise ValueError("Use an absolute site root ending in /lumasway.")
    if root != root.resolve():
        raise ValueError("Use a site root without symbolic links or parent components.")
    paths = [site / name for name in FILES]
    health = json.loads((site / "health.json").read_text(encoding="utf-8"))
    if health.get("app") != "com.lumasway.ios" or health.get("schemaVersion") != 1:
        raise ValueError("The source is not a LumaSway site.")
    draft = not production
    if health.get("draft") is not draft:
        raise ValueError("Draft and production artifacts use different deployment modes.")
    if production and (not host or not HOST.fullmatch(host) or host != health.get("host")):
        raise ValueError("Use the same approved hostname as the production site.")
    if draft:
        paths.append(site / "robots.txt")
    if any(path.is_symlink() or not path.is_file() for path in paths):
        raise ValueError("Missing site file or unexpected symbolic link.")
    digest = hashlib.sha256()
    for path in paths:
        digest.update(path.name.encode())
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    releases = root / "releases"
    releases.mkdir(parents=True, exist_ok=True)
    destination = releases / digest.hexdigest()[:16]
    if not destination.exists():
        with tempfile.TemporaryDirectory(dir=releases) as work:
            candidate = Path(work) / "site"
            candidate.mkdir(mode=0o755)
            for path in paths:
                target = candidate / path.name
                shutil.copyfile(path, target)
                target.chmod(0o644)
            try:
                candidate.rename(destination)
            except OSError as error:
                if error.errno not in (errno.EEXIST, errno.ENOTEMPTY):
                    raise
    if any((destination / path.name).read_bytes() != path.read_bytes() for path in paths):
        raise ValueError("The staged directory does not match the artifact.")

    locations = f"""    root {destination};
    index index.html;
    access_log off;
    add_header X-Content-Type-Options nosniff always;
    add_header Referrer-Policy no-referrer always;
    location = /health.json {{ default_type application/json; }}
    location = /favicon.png {{ default_type image/png; }}
    location / {{ try_files $uri $uri/ =404; }}
"""
    if production:
        return f"""# Install only in the LumaSway virtual host after DNS, filing and TLS are verified.
server {{
    listen 443 ssl;
    server_name {host};
    ssl_certificate /etc/letsencrypt/live/{host}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/{host}/privkey.pem;
{locations}}}
server {{
    listen 80;
    server_name {host};
    return 301 https://{host}$request_uri;
}}
"""
    return f"""# Private staging only. Traffic from external interfaces cannot reach this listener.
server {{
    listen 127.0.0.1:8086;
    server_name localhost;
{locations}}}
"""


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, required=True)
    parser.add_argument("--root", type=Path, default=Path("/var/www/lumasway"))
    parser.add_argument("--production-host")
    args = parser.parse_args()
    try:
        print(stage(args.site, args.root, args.production_host, args.production_host is not None), end="")
    except (OSError, ValueError) as error:
        parser.error(str(error))
