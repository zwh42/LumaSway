#!/usr/bin/env python3
"""Offline end-to-end studio checks using the local CLI and Python 3.9+."""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import statistics
import struct
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[1]
CHART = bytes(v if channel == primary or primary == 3 else 0
              for primary in range(4) for v in range(256) for channel in range(3))


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def header(width, height):
    return struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)


def write_png(path, rows):
    info = header(len(rows[0]) // 3, len(rows))
    data = zlib.compress(b"".join(b"\0" + row for row in rows))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", info) + chunk(b"IDAT", data) + chunk(b"IEND", b""))


def read_chart(path):
    """Decode our single RGB8 scanline independently of the Rust image stack."""
    data = path.read_bytes()
    if data[16:29] != header(1024, 1):
        raise ValueError("expected a non-interlaced 1024 x 1 RGB8 PNG")
    offset, stream = 8, bytearray()
    while offset < len(data):
        size, kind = struct.unpack_from(">I4s", data, offset)
        if kind == b"IDAT":
            stream.extend(data[offset + 8:offset + 8 + size])
        offset += 12 + size
    raw = zlib.decompress(stream)
    if len(raw) != len(CHART) + 1 or raw[0] > 4:
        raise ValueError("invalid chart scanline")
    row = bytearray(raw[1:])
    # No upper row, so Up predicts zero and Paeth predicts the left sample.
    for i in range(3, len(row)):
        left = row[i - 3]
        row[i] = (row[i] + (0, left, 0, left // 2, left)[raw[0]]) & 255
    return row


def expose(code, ev):
    encoded = code / 255
    linear = encoded / 12.92 if encoded <= .04045 else ((encoded + .055) / 1.055) ** 2.4
    linear = min(1, linear * 2 ** ev)
    encoded = 12.92 * linear if linear <= .0031308 else 1.055 * linear ** (1 / 2.4) - .055
    return round(255 * encoded)


def measure(repeats, action):
    times = []
    for _ in range(repeats):
        start = time.perf_counter_ns()
        action()
        times.append(round((time.perf_counter_ns() - start) / 1e6, 3))
    return {"samplesMs": times, "medianMs": statistics.median(times),
            "p95Ms": sorted(times)[math.ceil(.95 * len(times)) - 1]}


class Studio:
    def __init__(self, binary, root):
        self.binary, self.root = binary, root

    def invoke(self, *args, stdin=None):
        cmd = [str(self.binary), *map(str, args)]
        result = subprocess.run(cmd, input=stdin, capture_output=True, text=True, timeout=300)
        if result.returncode:
            raise RuntimeError(f"{args[0]} failed: {result.stderr or result.stdout}")
        return json.loads(result.stdout)

    def cli(self, *args):
        response = self.invoke(*args, "--json")
        if not response["ok"]:
            raise RuntimeError(response["error"])
        return response["result"]

    def mcp(self, name, **args):
        request = {"jsonrpc": "2.0", "method": "tools/call", "id": 1,
                   "params": {"name": name, "arguments": args}}
        reply = self.invoke("mcp", stdin=json.dumps(request) + "\n")
        if "error" in reply or reply["result"].get("isError"):
            raise RuntimeError(reply)
        return reply["result"]["structuredContent"]

    def check_color(self, checks, report):
        image = self.root / "chart.png"
        write_png(image, [CHART])
        original = sha256(image)
        project = self.root / "chart.photoproj"
        state = self.cli("project", "create", "--input", image, "--project", project)
        out = self.root / "cli.png"
        plan = self.root / "plan.json"
        ev_errors = {}
        for ev in (0, -1, 1):
            if ev:
                plan.write_text(json.dumps({"schemaVersion": 1, "assetId": state["assetId"],
                                            "requestId": f"ev-{ev}", "baseRevision": len(ev_errors) - 1,
                                            "operations": [{"id": "light.exposure", "op": "set", "value": ev}]}))
                self.cli("recipe", "apply", "--project", project, "--plan", plan)
            self.cli("export", "--project", project, "--out", out, "--format", "png", "--overwrite")
            ev_errors[str(ev)] = max(abs(a - expose(b, ev)) for a, b in zip(read_chart(out), CHART))
        report["maxError8BitByEV"] = ev_errors
        checks["sRGBLinearExposure"] = max(ev_errors.values()) <= 1
        other = self.root / "mcp.png"
        self.mcp("export_image", project=str(project), out=str(other), format="png")
        report["exportSHA256"] = {"cli": sha256(out), "mcp": sha256(other)}
        checks["sameEditedPng"] = sha256(out) == sha256(other)
        checks["chartPreserved"] = sha256(image) == original

    def check_sidecar(self, checks):
        source, dest = self.root / "source", self.root / "dest"
        source.mkdir()
        dest.mkdir()
        write_png(source / "chart.png", [CHART] * 16)
        (dest / "chart.png").write_bytes((source / "chart.png").read_bytes())
        before = sha256(dest / "chart.png")
        sidecar = dest / "chart.xmp"
        sidecar.write_text('<x:xmpmeta xmlns:x="adobe:ns:meta/">'
                           '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
                           '<rdf:Description xmlns:dc="http://purl.org/dc/elements/1.1/" '
                           'dc:description="KeepMe"/></rdf:RDF></x:xmpmeta>')
        picks = self.root / "picks.json"
        picks.write_text(json.dumps([{"itemId": "photo-00001", "flag": "picked", "rating": 4}]))
        result = self.cli("ingest", "copy", "--source", source, "--dest", dest,
                          "--layout", "flat", "--decisions", picks)
        checks["skippedDuplicate"] = (not result["errors"] and result["skippedExistingFiles"] == 1
                                      and before == sha256(dest / "chart.png") == sha256(source / "chart.png"))
        packet = ET.parse(sidecar)
        checks["preservedDescription"] = any(
            node.get("{http://purl.org/dc/elements/1.1/}description") == "KeepMe"
            for node in packet.iter())
        rating = "{http://ns.adobe.com/xap/1.0/}Rating"
        checks["updatedRating"] = any(node.get(rating) == "4" or (node.tag == rating and node.text == "4")
                                      for node in packet.iter())

    def check_series(self, checks, report):
        # Same patches at two brightness levels. Reuse the reviewed entry verbatim.
        projects, hashes = [], {}
        for value in (135, 110):
            src = self.root / f"gray-{value}.png"
            write_png(src, [bytes([value] * 128 * 3)] * 128)
            hashes[src] = sha256(src)
            project = src.with_suffix(".photoproj")
            self.cli("project", "create", "--input", src, "--project", project)
            projects.append(str(project))
        reference, target = projects
        plan = {"action": "plan", "reference": reference, "targets": [target],
                "batchId": "bench", "matchCell": 5, "previews": True}
        path = self.root / "series.json"
        path.write_text(json.dumps(plan))
        group = self.cli("series", "--request", path)
        checks["seriesParity"] = group == self.mcp("grade_series", request=plan)
        row = group["rows"][0]
        report["patchDeltaE00"] = [row["deltaBefore"], row["deltaAfter"]]
        checks["adaptExposure"] = (row["exposure"] == "adapted" and row["deltaAfter"] < 0.5
                                   and row["deltaAfter"] < row["deltaStyle"]
                                   and row["beforeJpeg"] != row["afterJpeg"])
        action = {"action": "apply", "entries": [row["entry"]]}
        path.write_text(json.dumps(action))
        applied = self.cli("series", "--request", path, "--confirm")
        replay = self.mcp("grade_series", request=action, confirm=True)
        action["action"] = "undo"
        undo = self.mcp("grade_series", request=action, confirm=True)
        state = self.cli("inspect", "--project", target)["project"]
        checks["seriesReplayUndo"] = (applied["rows"][0]["status"] == "applied"
                                      and replay["rows"][0]["status"] == "replayed"
                                      and undo["rows"][0]["status"] == "undone"
                                      and state["currentRevision"] == 2 and state["recipe"]["lightExposure"] == 0
                                      and all(sha256(src) == digest for src, digest in hashes.items()))
        path.write_text(json.dumps(plan))
        return path

    def run(self, args, report):
        checks = report["checks"]
        self.check_color(checks, report)
        self.check_sidecar(checks)
        image, project = self.root / "large.png", self.root / "large.photoproj"
        rows = [bytes(c for x in range(256) for c in (x, y, (x + y) % 256)) for y in range(256)]
        write_png(image, [row * 4 for row in rows] * 3)
        self.cli("project", "create", "--input", image, "--project", project)
        folder = self.root / "ingest"
        folder.mkdir()
        for i in range(args.photos):
            path = folder / f"{i:05}.png"
            write_png(path, [rows[(y + i) % 256] for y in range(64)])
            os.utime(path, (1700000000 + i, 1700000000 + i))
        scan = ("ingest", "scan", "--source", folder)
        cli = self.cli(*scan, "--fast")
        mcp = self.mcp("ingest_scan_and_group", source=str(folder), metadataOnly=True)
        for catalog in (cli, mcp):
            catalog.pop("elapsedMs", None)
        checks["sameCatalog"] = len(cli["items"]) == args.photos and cli == mcp
        series = self.check_series(checks, report)
        analysis = self.cli("analyze", "--project", project)
        checks["layoutParity"] = (analysis["analysis"]["composition"]["colorLayout"]["version"] == 1
                                  and analysis == self.mcp("analyze_photo", project=str(project)))
        cache = self.root / "catalog.json"
        catalog = self.cli(*scan, "--out", cache)
        ref = catalog["items"][0]["id"]
        review = ("ingest", "review", "--catalog", cache, "--reference-id", ref)
        ranked = self.cli(*review)
        checks["referenceSearch"] = (len(ranked["referenceHits"]) == args.photos - 1
                                     and ranked["selectedIds"] == self.cli("ingest", "review", "--catalog", cache)["selectedIds"])
        tasks = {
            "reviewByReference": review,
            "planSeries": ("series", "--request", series),
            "scanMetadata": (*scan, "--fast"),
            "scanVisual": scan,
            "analyze": ("analyze", "--project", project),
            "preview": ("preview", "--project", project, "--out", self.root / "small.png",
                        "--max-edge", "512", "--overwrite"),
            "export": ("export", "--project", project, "--out", self.root / "full.png",
                       "--format", "png", "--overwrite"),
        }
        for name, command in tasks.items():
            report["timing"][name] = measure(args.repeats, lambda: self.cli(*command))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, default=ROOT / "target/release/lumasway")
    parser.add_argument("--out", type=Path, help="New output directory for JSON and Markdown")
    parser.add_argument("--photos", type=int, default=100)
    parser.add_argument("--repeats", type=int, default=5)
    args = parser.parse_args()
    if not 1 <= args.photos <= 10000 or not 1 <= args.repeats <= 100:
        parser.error("use 1..10000 photos and 1..100 repeats")
    if not args.cli.is_file():
        parser.error(f"missing CLI at {args.cli}, run cargo build --release -p lumasway-cli")
    if args.out:
        args.out.mkdir(parents=True, exist_ok=False)
    report = {"schemaVersion": 1, "platform": platform.platform(), "cliSHA256": sha256(args.cli),
              "photos": args.photos, "repeats": args.repeats, "checks": {}, "timing": {}}
    try:
        with tempfile.TemporaryDirectory(prefix="studio-bench-") as directory:
            Studio(args.cli.resolve(), Path(directory)).run(args, report)
    except (RuntimeError, ValueError, KeyError, OSError, ET.ParseError, subprocess.TimeoutExpired) as error:
        report["error"] = str(error)
    report["passed"] = "error" not in report and all(report["checks"].values())
    result = json.dumps(report, indent=2, ensure_ascii=False)
    print(result)
    if args.out:
        (args.out / "studio.json").write_text(result + "\n", encoding="utf-8")
        lines = ["# Studio benchmark", "", "PASS" if report["passed"] else "FAIL", "",
                 f'{args.photos} photos, {args.repeats} samples per command', "",
                 "| CLI task | Median ms | P95 ms |", "|---|---:|---:|"]
        for name, row in report["timing"].items():
            lines.append(f'| {name} | {row["medianMs"]:.3f} | {row["p95Ms"]:.3f} |')
        lines.extend(["", *[f"- [{'x' if ok else ' '}] {key}" for key, ok in report["checks"].items()]])
        if "error" in report:
            lines.extend(["", "~~~", report["error"], "~~~"])
        (args.out / "studio.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
