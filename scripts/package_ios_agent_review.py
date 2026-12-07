#!/usr/bin/env python3
"""Package an iOS Agent QA run as a bilingual, offline photographic review."""
import argparse
import csv
import html
import json
import re
import shutil
from pathlib import Path

FIXTURE = Path(__file__).resolve().parents[1] / "fixtures/ios/agent-quality-cases.json"
EVIDENCE_LABELS = {
    "loopback-substitute": "本机替身 / Loopback substitute",
    "local-inference": "本机模型推理 / Local inference",
    "local-inference-replay": "本机模型回复重放 / Recorded local-model replies",
    "live-provider": "真实服务商 / Live provider",
}
STYLE = """
:root { color-scheme: light dark; font: 100%/1.55 system-ui, sans-serif; }
body { margin: auto; padding: 2rem clamp(1rem, 4vw, 3rem); max-width: 72rem; }
h1 { font-size: clamp(2rem, 5vw, 3rem); line-height: 1.12; margin: 0 0 0.75rem; }
h2 { font-size: 1.35rem; line-height: 1.35; margin: 0; }
p { margin: 0.4rem 0; }
header { margin-bottom: 2rem; }
article { padding: 1.35rem 0; border-top: 1px solid GrayText; }
figure { margin: 0; }
.pair { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 0.8rem; margin: 0.8rem 0; }
img { display: block; width: 100%; height: auto; max-height: 30rem; object-fit: contain; background: #1c1c1c; }
figcaption { padding-top: 0.35rem; }
.note { color: GrayText; overflow-wrap: anywhere; }
@media (max-width: 32rem) { .pair { grid-template-columns: 1fr; } }
"""


def load_run(run):
    cases = json.loads(FIXTURE.read_text(encoding="utf-8"))
    report = json.loads((run / "quality.json").read_text(encoding="utf-8"))
    case_ids = [case["id"] for case in cases]
    if len(case_ids) != 20 or len(set(case_ids)) != 20 or not all(
        re.fullmatch(r"[a-zA-Z0-9-]+", case_id) for case_id in case_ids
    ):
        raise ValueError("Expected the 20 pinned bilingual cases.")
    if report["schemaVersion"] != 1 or report["inputMode"] != "summary":
        raise ValueError("Expected a version 1 summary-mode iOS QA report.")
    if report["evidence"] not in EVIDENCE_LABELS:
        raise ValueError("Unknown evidence type.")
    outcomes = report["outcomes"]
    if [outcome["id"] for outcome in outcomes] != case_ids:
        raise ValueError("The run must contain all 20 cases in fixture order.")
    for entry in outcomes:
        if "mechanicalIssue" not in entry:
            if not isinstance(entry.get("directionIssues"), list):
                raise ValueError(f"Missing direction results for {entry['id']}.")
            for file in ("before.png", "after.png"):
                if not (run / entry["id"] / file).is_file():
                    raise ValueError(f"Missing {file} for {entry['id']}.")
    return cases, report


def read_review(path, case_ids):
    if path is None:
        return {}
    with path.open(encoding="utf-8-sig", newline="") as file:
        rows = list(csv.DictReader(file))
    if [row.get("id") for row in rows] != case_ids:
        raise ValueError("The review CSV must retain all case IDs in order.")
    reviews = {}
    for row in rows:
        decision = (row.get("decision") or "").strip().lower()
        if decision not in {"pass", "fail", ""}:
            raise ValueError("Enter pass or fail in decision, or leave it blank.")
        reviews[row["id"]] = (decision, row.get("notes") or "")
    return reviews


def render_html(cases, report, reviews):
    esc = html.escape
    live = report["evidence"] == "live-provider"
    label = EVIDENCE_LABELS[report["evidence"]]
    outcomes = report["outcomes"]
    legal = sum("mechanicalIssue" not in row for row in outcomes)
    checks = sum(row.get("directionIssues") == [] for row in outcomes)
    rated = sum(bool(decision) for decision, _ in reviews.values())
    confirmed = sum(decision == "pass" for decision, _ in reviews.values())
    if report["evidence"] == "local-inference":
        gate = "本机模型基准 / Local model benchmark"
    elif report["evidence"] == "local-inference-replay":
        gate = "相同模型回复的引擎对照 / Engine comparison using the same model replies"
    elif not live:
        gate = "仅用于流程验收 / Workflow evidence only"
    elif rated != 20:
        gate = "摄影复核尚未完成 / Photographic review pending"
    elif legal == 20 and confirmed >= 18:
        gate = "达到评测门槛 / Evaluation thresholds met"
    else:
        gate = "评测门槛未达到 / Evaluation thresholds unmet"

    sections = []
    for case, outcome in zip(cases, outcomes, strict=True):
        case_id = esc(case["id"])
        decision, notes = reviews.get(case["id"], ("", ""))
        issue = outcome.get("mechanicalIssue")
        directions = outcome.get("directionIssues", [])
        if issue:
            image_pair = f'<p>未完成预览或提交 / Preview or commit incomplete · {esc(issue)}</p>'
        else:
            image_pair = (
                '<div class="pair">'
                f'<figure><img src="cases/{case_id}/before.png" alt="调整前 / Before" loading="lazy">'
                '<figcaption>调整前 / Before</figcaption></figure>'
                f'<figure><img src="cases/{case_id}/after.png" alt="调整后 / After" loading="lazy">'
                '<figcaption>调整后 / After</figcaption></figure></div>'
            )
            if directions:
                image_pair += '<p class="note">' + esc(" · ".join(directions)) + '</p>'
        review = f'<p class="note">人工判定 / Human review · {esc(decision)} {esc(notes)}</p>' if decision else ""
        sections.append(
            f'<article><h2 lang="{esc(case["locale"])}">{esc(case["prompt"])}</h2>'
            f'<p class="note">{case_id}</p>{image_pair}<p lang="en">{esc(case["review"])}</p>{review}</article>'
        )

    return (
        '<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        f'<title>弄影调色复核 / LumaSway grading review</title><style>{STYLE}</style></head><body>'
        '<header><h1>弄影调色复核 <span lang="en">LumaSway grading review</span></h1>'
        f'<p><strong>{label}</strong> · {esc(report["provider"])} · {esc(report["model"])}</p>'
        f'<p>方案通过 / Mechanical {legal}/20 · 控件方向 / Control direction {checks}/20</p>'
        f'<p>已复核 / Reviewed {rated}/20 · 方向确认 / Confirmed {confirmed} · {gate}</p>'
        f'<p class="note">{esc(report["completedAt"])} · {report["elapsedSeconds"]:.1f} s · '
        f'源图 SHA‑256 / Source SHA-256 {esc(report["sourceSHA256"])}</p>'
        '<p><a href="photography-review.csv">摄影复核表 / Photographic review CSV</a></p></header>'
        f'<main>{"".join(sections)}</main></body></html>'
    )


def package(run, output, review):
    cases, report = load_run(run)
    reviews = read_review(review, [case["id"] for case in cases])
    page = render_html(cases, report, reviews)
    output.mkdir(parents=True)
    for row in report["outcomes"]:
        if "mechanicalIssue" in row:
            continue
        case_id = row["id"]
        destination = output / "cases" / case_id
        destination.mkdir(parents=True)
        for name in ("before.png", "after.png"):
            shutil.copyfile(run / case_id / name, destination / name)
    shutil.copyfile(run / "quality.json", output / "quality.json")
    (output / "index.html").write_text(page, encoding="utf-8")
    with (output / "photography-review.csv").open("w", encoding="utf-8-sig", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(("id", "decision", "notes"))
        for case in cases:
            writer.writerow((case["id"], *reviews.get(case["id"], ("", ""))))
    print(output / "index.html")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--review", type=Path, help="Optionally provide a filled photography-review.csv.")
    args = parser.parse_args()
    try:
        package(args.run, args.out, args.review)
    except (KeyError, OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
