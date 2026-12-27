"""Recount topic mentions in the December 2026 App Store study without exporting review text.

Pass the two directories of <app>-<region>.json feeds in page order. With no directories
the command reads both live pages in memory. The public feeds roll over, so live counts vary.
No names, individual IDs, text, or per-review rows are written.
"""

import argparse
from collections import Counter
from itertools import combinations
import json
from pathlib import Path
import re
import urllib.request


APPS = {
    "Lightroom": 878783582, "LRiPad": 804177739, "CaptureOne": 1514081672,
    "Darkroom": 953286746, "Photomator": 1444636541, "Luminar": 1584373150,
    "Nitro": 1591292532, "Snapseed": 439438619, "VSCO": 588013838,
    "Polarr": 988173374, "Evoto": 6596737043, "PixCake": 6743614900, "Xingtu": 1500526240,
}
TOPICS = {
    "presets": r"\b(presets?|filters?|luts?)\b|预设|滤镜|濾鏡|預設",
    "organization": r"\b(search(es|ing)?|organize|reorder|sorting|folders?|albums?|favorites|favourites|library|collections?)\b|图库|相册|文件夹|搜索|收藏|排序|筛选|分類|分类|相簿",
    "interaction": r"\b(ui|ux|menus?|toolbar|buttons?|swipe|sliders?|layout|gestures?|taps?|tapping|workflows?|intuitive|unintuitive|shortcuts?|interface|scroll(ing)?|drag(ging)?|zoom|pinch|navigation)\b|界面|交互|布局|滑动|滑块|滑杆|拖动|按钮|手势|缩放|快捷键|直观|菜单",
    "undo_compare": r"\b(undo(ing|ne)?|redo(ing)?|(edit|version) history|revert(ed|s|ing)?)\b|\bbefore( and | ?[&/] ?| vs[.]? |[- ])after\b|撤回|撤销|还原原图|前后对比|对比原图|对比原片|历史记录",
    "reliability": r"\b(crash(es|ing|ed)?|freez(e|es|ing)|frozen?|unstable|slow(er|ing|ly)?|lag(s|gy|ging)?|glitch(es|y)?|hang(s|ing)?|stuck|loading|overheat(s|ing)?)\b|闪退|卡死|卡退|卡顿|崩溃|加载|卡住|黑屏|白屏|发热|发烫",
    "output": r"\b(exports?|exporting|exported|saving|resolution|file size|compression)\b|导出|保存|画质|清晰度|压缩|分辨率|輸出",
    "cost": r"\b(pay(s|ing)?|paid|billing|prices?|pricing|costs?|subscriptions?|subscrib(e|ed|ing)|trials?|refund(s|ed)?|purchase[ds]?|expensive)\b|收费|会员|订阅|续费|扣费|价格|退款|付费|充钱|退钱|VIP",
}


def entries(app, region, page, directory=None):
    if directory:
        data = json.loads((directory / f"{app}-{region}.json").read_bytes())
    else:
        url = (f"https://itunes.apple.com/{region}/rss/customerreviews/page={page}/"
               f"id={APPS[app]}/sortby=mostrecent/json")
        with urllib.request.urlopen(url, timeout=25) as response:
            data = json.load(response)
    return data["feed"].get("entry", [])


def analyze(pages):
    seen = set()
    report = Counter()
    intersections = {}
    dimensions = {}
    for page, directory in enumerate(pages, 1):
        for app in APPS:
            for region in ("cn", "us"):
                rows = entries(app, region, page, directory)
                group = f"{app}-{region}"
                report["nonempty_feeds"] += bool(rows)
                report["entries"] += len(rows)
                for review in rows:
                    key = review["id"]["label"]
                    if key in seen:
                        continue
                    seen.add(key)
                    report[f"unique_page_{page}"] += 1
                    if not review["updated"]["label"].startswith("2026-"):
                        continue
                    stars = int(review["im:rating"]["label"])
                    rating = "1-2" if stars < 3 else ("3" if stars == 3 else "4-5")
                    text = " ".join((review["title"]["label"] + " " + review["content"]["label"]).split())
                    tags = [topic for topic, pattern in TOPICS.items() if re.search(pattern, text, re.I)]
                    for field in ("total", f"page_{page}", region, rating, group):
                        dimensions.setdefault(field, Counter()).update(["n", *tags])
                    # One contribution per unordered pair. A review can discuss several issues.
                    for left, right in combinations(sorted(tags), 2):
                        pair = intersections.setdefault(f"{left}+{right}", Counter())
                        pair.update(["n", rating, region, app])
    return {"coverage": dict(report, unique=len(seen)), "2026": dimensions,
            "topic_pairs_2026": intersections}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pages", type=Path, nargs="*")
    args = parser.parse_args()
    if args.pages and len(args.pages) != 2:
        parser.error("Supply both page directories, or neither for the live feeds.")
    print(json.dumps(analyze(args.pages or [None, None]), indent=2, sort_keys=True))
