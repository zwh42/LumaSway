"""Offline CLI, MCP and Mac FFI replay. No network, accounts or app library."""
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
RELEASE = ROOT / "target/release"
CLI = RELEASE / "lumasway"
PHOTO = ROOT / "docs/planning/ios-prototype/rainy-street.jpg"


def cli(*args):
    response = subprocess.check_output([CLI, *args, "--json"])
    return json.loads(response)["result"]


def native(folder, project, request, *, style=False):
    src = folder / "review.c"
    src.write_text("""
#include "lumasway_ffi.h"
#include <stdio.h>
int main(int argc, char **argv) {
    char *error = NULL;
    LumaSwaySession *s = lumasway_session_open(argv[1], &error);
    if (!s) return 1;
    char *reply = lumasway_session_review_plan_json(s, argv[2], &error);
    if (!reply) return 2;
    puts(reply);
    lumasway_string_free(reply);
    lumasway_session_free(s);
    return 0;
}
""")
    if style:
        src.write_text(src.read_text().replace("lumasway_session_review_plan_json", "lumasway_session_style_review_json"))
    frameworks = "CoreFoundation SystemConfiguration Security Foundation CoreGraphics ImageIO CoreImage Metal Accelerate"
    exe = folder / "review"
    subprocess.run(["clang", "-I", ROOT / "crates/lumasway-ffi/include", src, RELEASE / "liblumasway_ffi.a",
                    *[item for f in frameworks.split() for item in ("-framework", f)],
                    "-liconv", "-lz", "-lc++", "-o", exe], check=True)
    return json.loads(subprocess.check_output([exe, project, json.dumps(request)]))


def verify(folder):
    project = folder / "scene.photoproj"
    info = cli("project", "create", "--input", PHOTO, "--project", project)
    plan = dict(schemaVersion=1, assetId=info["assetId"], baseRevision=0, requestId="review",
                operations=[dict(op="set", id="light.exposure", value=3)])
    points = [dict(x=0.5, y=0.5, goal="color")]
    request = dict(plan=plan, points=points)
    path, samples = folder / "plan.json", folder / "points.json"
    path.write_text(json.dumps(plan))
    samples.write_text(json.dumps(points))
    report = cli("review-plan", "--project", project, "--plan", path, "--points", samples)
    rpc = dict(jsonrpc="2.0", id=1, method="tools/call",
               params=dict(name="review_plan", arguments=dict(project=str(project), **request)))
    response = subprocess.check_output([CLI, "mcp"], input=(json.dumps(rpc) + "\n").encode())
    assert report == json.loads(response)["result"]["structuredContent"]
    assert report == native(folder, project, request)
    assert set(report["confirm"]) == {"point", "exposure"}
    assert report["checks"][0]["failed"] and "highlights" in report["risks"]
    print("CLI, MCP and FFI agree", report["after"]["nearWhite"], report["checks"][0]["deltaE"])
    cases = json.loads((ROOT / "fixtures/ios/agent-quality-cases.json").read_text())
    assert len(cases) == 20
    for index, row in enumerate(cases):
        args = ["ai", "plan", "--project", project, "--profile", "mock", "--prompt", row["prompt"]]
        first = folder / f"first-{index}.json"
        proposal = cli(*args, "--out", first)
        measured = cli("review-plan", "--project", project, "--plan", first,
                       "--points", samples, "--strength", "0.8")
        second = cli(*args, "--refine", first, "--strength", "0.8", "--points", samples)
        assert proposal["review"]["baseRevision"] == measured["baseRevision"] == second["review"]["baseRevision"] == 0
        assert json.loads(first.read_text()) == proposal["plan"]
        assert second["review"]["checks"][0]["point"] == points[0]
        print(row["id"], measured["risks"], second["review"]["risks"])
    assert cli("inspect", "--project", project)["project"]["currentRevision"] == 0
    print("20 offline cases passed. No photo-quality rating.")

    # Repeat on a committed nonidentity recipe, including a project-local asset.
    cube = folder / "tone.cube"
    cube.write_text("LUT_1D_SIZE 2\n0 0 0\n0.94 0.91 0.88\n")
    lut = cli("lut", "import", "--project", project, "--file", cube)
    base = dict(plan, requestId="graded", operations=[
        dict(op="set", id="geometry.crop", value=dict(x=0.1, y=0.1, width=0.8, height=0.8)),
        dict(op="set", id="curve.master", value=[[0, 0], [0.5, 0.57], [1, 1]]),
        dict(op="set", id="look.lut", value=dict(sha256=lut["sha256"], strength=0.6)),
        dict(op="set", id="light.exposure", value=-0.4),
    ])
    path.write_text(json.dumps(base))
    cli("recipe", "apply", "--project", project, "--plan", path)
    plan["baseRevision"] = 1
    path.write_text(json.dumps(plan))
    graded = cli("review-plan", "--project", project, "--plan", path, "--points", samples)
    assert graded == native(folder, project, request) and graded["before"] != report["before"]
    assert cli("inspect", "--project", project)["project"]["currentRevision"] == 1
    print("CLI and FFI agree after crop, curve, LUT and negative exposure.")


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        verify(Path(directory))
