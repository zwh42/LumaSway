"""Replay the same offline comparison through the Mac library, CLI and MCP."""
from hashlib import sha256
import json
from pathlib import Path
from struct import pack
import subprocess
from tempfile import TemporaryDirectory

from verify_proposal_review import cli, native, PHOTO, CLI


def reference(folder, index):
    # Eight independent synthetic ramps with different blue offsets, no metadata.
    path = folder / f"swatch-{index}.bmp"
    rgb = bytes(v for y in range(32) for x in range(32) for v in (index * 24, x * 7, y * 7))
    header = pack("<2sIHHI", b"BM", 54 + len(rgb), 0, 0, 54)
    dib = pack("<IIIHHIIIIII", 40, 32, 32, 1, 24, 0, len(rgb), 0, 0, 0, 0)
    path.write_bytes(header + dib + rgb)
    return str(path)


def verify(folder):
    original = sha256(PHOTO.read_bytes()).digest()
    project = folder / "scene.photoproj"
    cli("project", "create", "--input", PHOTO, "--project", project)
    ids = ["fuji-classic-chrome", "atlas-night-ferry"]
    review = dict(presets=ids, references=[reference(folder, i) for i in range(8)],
                  preference=dict(order=ids[::-1], reason="暖光"))
    review["series"] = [str(PHOTO), review["references"][2]]
    args = dict(project=str(project), review=review)
    request = folder / "request.json"
    request.write_text(json.dumps(args))
    result = cli("style-review", "--request", request)
    rpc = dict(jsonrpc="2.0", id=1, method="tools/call",
               params=dict(name="style_review", arguments=args))
    response = subprocess.check_output([CLI, "mcp"], input=(json.dumps(rpc) + "\n").encode())
    assert result == json.loads(response)["result"]["structuredContent"]
    assert result == native(folder, project, review, style=True)
    assert result["series"][0]["measured"] == result["before"]
    assert [r["index"] for r in result["series"]] == [0, 1]
    assert result["preference"] == review["preference"] and len(result["fits"]) == 100
    assert result["profile"]["count"] == 8 and str(folder) not in json.dumps(result)
    refs = review.pop("references")
    review["profile"] = result["profile"]
    request.write_text(json.dumps(args))
    assert result == cli("style-review", "--request", request)
    chosen = result["candidates"][1]
    print("Style parity", chosen["strength"], chosen["after"]["median"], chosen["after"]["chroma"])
    for bad in [dict(series=refs), dict(references=[refs[0]] * 8),
                dict(profile=dict(result["profile"], count=2)),
                dict(preference=dict(order=ids[:1], reason="missing ID")),
                dict(profile=result["profile"], references=refs)]:
        request.write_text(json.dumps(dict(project=str(project), review=dict(presets=ids, **bad))))
        assert subprocess.run([CLI, "style-review", "--request", request, "--json"],
                              capture_output=True).returncode != 0
    assert cli("inspect", "--project", project)["project"]["currentRevision"] == 0
    assert sha256(PHOTO.read_bytes()).digest() == original
    print("Style review, profile replay, invalid inputs and original protection passed.")


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        verify(Path(directory))
