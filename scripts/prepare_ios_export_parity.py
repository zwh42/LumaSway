#!/usr/bin/env python3
"""Generate CLI reference hashes for the iOS export parity test."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
PHOTO = ROOT / "docs/planning/ios-prototype/rainy-street.jpg"


def generate(cli, output):
    def run(*arguments):
        result = subprocess.check_output([str(cli.resolve()), "--json", *map(str, arguments)], text=True)
        return json.loads(result)["result"]

    operations = [
        {"op": "set", "id": "light.exposure", "value": 0.35},
        {"op": "set", "id": "light.contrast", "value": 12},
        {"op": "set", "id": "curve.master", "value": [[0, 0], [0.27, 0.19], [0.72, 0.81], [1, 1]]},
        {"op": "set", "id": "curve.red", "value": [[0, 0], [0.53, 0.48], [1, 1]]},
        {"op": "set", "id": "grading.shadows.hue", "value": 215},
        {"op": "set", "id": "grading.shadows.sat", "value": 18},
        {"op": "set", "id": "grading.highlights.hue", "value": 38},
        {"op": "set", "id": "grading.highlights.sat", "value": 12},
        {"op": "set", "id": "local.1.enabled", "value": 1},
        {"op": "set", "id": "local.1.a.kind", "value": 4},
        {"op": "set", "id": "local.1.a.stretch", "value": 1.6},
        {"op": "set", "id": "local.1.exposure", "value": 0.3},
        {"op": "set", "id": "point.1.chroma", "value": -15},
        {"op": "set", "id": "frame.style", "value": 3},
        {"op": "set", "id": "frame.inset", "value": 5},
        {"op": "set", "id": "geometry.crop", "value": {"x": 0.15, "y": 0.1, "width": 0.7, "height": 0.8}},
    ]
    maximum_edge = 640
    quality = 92
    cases = []
    with tempfile.TemporaryDirectory(prefix="lumasway-ios-parity-") as temporary:
        root = Path(temporary)
        project = root / "sample.photoproj"
        run("project", "create", "--input", PHOTO, "--project", project, "--portable")
        info = run("inspect", "--project", project)["project"]
        plan = root / "plan.json"
        plan.write_text(json.dumps({
            "schemaVersion": 1, "assetId": info["assetId"], "baseRevision": 0, "requestId": "ios-export-parity",
            "summary": "Export parity", "operations": operations,
        }), encoding="utf-8")
        run("recipe", "apply", "--project", project, "--plan", plan)
        for file_format, suffix in (("jpeg", "jpg"), ("png", "png"), ("webp", "webp"), ("tiff16", "tiff")):
            for color_space in ("srgb", "display-p3"):
                path = root / f"{file_format}-{color_space}.{suffix}"
                run("export", "--project", project, "--out", path, "--format", file_format,
                    "--color-space", color_space, "--quality", quality, "--max-edge", maximum_edge)
                cases.append({"format": file_format, "colorSpace": color_space,
                              "sha256": sha256(path.read_bytes()).hexdigest()})
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({"sourceSha256": sha256(PHOTO.read_bytes()).hexdigest(), "quality": quality,
                                  "maxEdge": maximum_edge, "operations": operations, "cases": cases}, indent=2) + "\n",
                      encoding="utf-8")
    print(f"{len(cases)} CLI export reference hashes: {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, default=ROOT / "target/release/lumasway")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    generate(args.cli, args.out)
