#!/usr/bin/env python3
"""Build the support site from the iOS app's bundled privacy text."""
import argparse
import datetime
import html
import json
from pathlib import Path
import re

SITE = Path(__file__).resolve().parent
RELEASE = SITE.parent
RESOURCES = RELEASE.parent / "Resources"
LOCALES = {"en-US": "en", "zh-Hans": "zh-Hans"}
FIELDS = {"host", "operatorName", "supportEmail", "websiteFilingNumber", "appFilingNumber", "privacyEffectiveDate"}
HOST = re.compile(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}")
EMAIL = re.compile(r"[A-Za-z0-9.!_+%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
STYLE = """
:root{color-scheme:light dark;font:100%/1.65 system-ui,sans-serif}
body{margin:auto;max-width:45rem;padding:1.5rem;background:#f7f5ef;color:#22211c}
nav,footer{border-block-end:1px solid #918b7e;padding-block:.75rem;display:flex;gap:1rem;flex-wrap:wrap}
main{padding:1.5rem 0 2rem}h1{font-size:clamp(2rem,6vw,3.2rem);line-height:1.15;letter-spacing:-.04em}
h2{font-size:1.15rem;margin:1.5rem 0 .35rem}p{margin:.4rem 0 1em}
a{color:inherit;text-underline-offset:.22em}footer{border:0;border-block-start:1px solid #918b7e}
aside{padding:.7rem;background:#eedbae;color:#241e14}
@media(prefers-color-scheme:dark){body{background:#191916;color:#f4f1e6}}
"""


def esc(value):
    return html.escape(value, quote=True)


def read_contact(path, draft):
    if path is None and not draft:
        raise ValueError("Supply an operator and support contact with --config, or use --draft.")
    data = json.loads((path or SITE / "contact.example.json").read_text(encoding="utf-8"))
    if set(data) != FIELDS or any(not isinstance(value, str) for value in data.values()):
        raise ValueError("Use the fields in contact.example.json.")
    data = {key: value.strip() for key, value in data.items()}
    if not draft:
        if not HOST.fullmatch(data["host"]) or data["host"].endswith((".example", ".invalid", ".test")):
            raise ValueError("Provide the confirmed public DNS hostname.")
        if not data["operatorName"] or not EMAIL.fullmatch(data["supportEmail"]):
            raise ValueError("Provide the confirmed operator name and contact email.")
        domain = data["supportEmail"].rsplit("@", 1)[1].lower()
        if domain in {"example.com", "example.net", "example.org"}:
            raise ValueError("Provide an active support mailbox.")
        datetime.date.fromisoformat(data["privacyEffectiveDate"])
    return data


def page(lang, title, body, contact, draft):
    zh = lang == "zh-Hans"
    brand = "弄影" if zh else "LumaSway"
    support = "支持" if zh else "Support"
    privacy = "隐私政策" if zh else "Privacy"
    other = '<a href="/support-en.html" lang="en">English</a>' if zh else '<a href="/support-zh-Hans.html" lang="zh-Hans">简体中文</a>'
    banner = '<aside>发布草稿 · Release draft</aside>' if draft else ""
    notices = [esc(contact["operatorName"])] if contact["operatorName"] else []
    for key in ("websiteFilingNumber", "appFilingNumber"):
        if contact[key]:
            notices.append(f'<a href="https://beian.miit.gov.cn/">{esc(contact[key])}</a>')
    return (
        f'<!doctype html>\n<html lang="{lang}"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        f'<title>{esc(title)}</title><style>{STYLE}</style>'
        f'{"<meta name=robots content=noindex>" if draft else ""}</head><body>'
        f'<nav><a href="/">{brand}</a><a href="/support-{lang}.html">{support}</a>'
        f'<a href="/privacy-{lang}.html">{privacy}</a>{other}</nav>{banner}'
        f'<main><h1>{esc(title)}</h1>{body}</main><footer>{" ".join(notices)}</footer></body></html>\n'
    )


def build(out, config, draft):
    contact = read_contact(config, draft)
    out.mkdir(parents=True, exist_ok=True)
    for locale, lang in LOCALES.items():
        zh = lang == "zh-Hans"
        metadata = json.loads((RELEASE / "metadata" / f"{locale}.json").read_text(encoding="utf-8"))
        policy = (RESOURCES / f"PrivacyPolicy-{lang}.txt").read_text(encoding="utf-8")
        sections = []
        for section in policy.strip().split("\n\n"):
            title, body = section.split("\n", 1)
            sections.append(f"<h2>{esc(title)}</h2><p>{esc(body)}</p>")
        if contact["privacyEffectiveDate"]:
            label = "生效日期" if zh else "Effective date"
            sections.insert(0, f"<p>{label} · {esc(contact['privacyEffectiveDate'])}</p>")
        email = contact["supportEmail"]
        contact_line = (f'<p><a href="mailto:{esc(email)}">{esc(email)}</a></p>' if email else
                        "<p>支持邮箱待确认。</p>" if zh else "<p>Support email pending.</p>")
        support_title = "弄影支持" if zh else "LumaSway Support"
        privacy_title = "弄影隐私政策" if zh else "LumaSway Privacy Policy"
        support_body = (
            "<p>无法导入时，可从「文件」重试，并确认选中的照片已下载到设备。RAW 无法完整解码时，弄影可能仅提供内嵌预览。</p>"
            "<p>如需反馈，请提供 App 版本、iOS 版本和复现步骤。请勿附上私密照片或 API 密钥。</p>"
            if zh else
            "<p>If import fails, try Files and check that the photo is downloaded to the device. Some RAW files may open as an embedded preview.</p>"
            "<p>When contacting support, share the app version, iOS version and steps to reproduce. Keep private photos and API keys out of the message.</p>"
        )
        for key, title, body in [
            ("supportPath", support_title, support_body + contact_line),
            ("privacyPath", privacy_title, "".join(sections) + contact_line),
        ]:
            (out / Path(metadata[key]).name).write_text(page(lang, title, body, contact, draft), encoding="utf-8")
    body = '<p>照片调色与可预览的对话方案。</p><p>Photo editing with reviewable suggestions.</p>'
    (out / "index.html").write_text(page("zh-Hans", "弄影 · LumaSway", body, contact, draft), encoding="utf-8")
    (out / "health.json").write_text(json.dumps({
        "app": "com.lumasway.ios", "schemaVersion": 1, "draft": draft, "host": contact["host"],
    }) + "\n", encoding="utf-8")
    if draft:
        (out / "robots.txt").write_text("User-agent: *\nDisallow: /\n", encoding="utf-8")
    else:
        (out / "robots.txt").unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--config", type=Path)
    parser.add_argument("--draft", action="store_true")
    args = parser.parse_args()
    try:
        build(args.out, args.config, args.draft)
    except (OSError, ValueError) as error:
        parser.error(str(error))
