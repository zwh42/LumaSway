#!/usr/bin/env python3
"""Build the support site from the iOS app's bundled privacy text."""
import argparse
import datetime
from hashlib import sha256
import html
import json
from pathlib import Path
import re
import shutil

SITE = Path(__file__).resolve().parent
RELEASE = SITE.parent
RESOURCES = RELEASE.parent / "Resources"
LOCALES = {"en-US": "en", "zh-Hans": "zh-Hans"}
FIELDS = {"host", "operatorName", "supportEmail", "websiteFilingNumber", "appFilingNumber", "privacyEffectiveDate"}
SUPPORT_FIELDS = {"supportAddress", "supportPhone", "privacyEmail"}
HOST = re.compile(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}")
EMAIL = re.compile(r"[A-Za-z0-9.!_+%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
PHONE = re.compile(r"\+?[0-9]+")
BASE_PATH = re.compile(r"(?:/[A-Za-z0-9][A-Za-z0-9_-]*)*")
STYLE = """
:root{color-scheme:light dark;font:100%/1.65 system-ui,sans-serif}
body{margin:auto;max-width:45rem;padding:1.5rem;background:#f7f5ef;color:#22211c}
nav,footer{border-block-end:1px solid #918b7e;padding-block:.75rem;display:flex;gap:1rem;flex-wrap:wrap}
main{padding:1.5rem 0 2rem}h1{font-size:clamp(2rem,6vw,3.2rem);line-height:1.15;letter-spacing:-.04em}
h2{font-size:1.15rem;margin:1.5rem 0 .35rem}p{margin:.4rem 0 1em}
a{color:inherit;text-underline-offset:.22em}footer{border:0;border-block-start:1px solid #918b7e}
address{font-style:normal}
aside{padding:.7rem;background:#eedbae;color:#241e14}
@media(prefers-color-scheme:dark){body{background:#191916;color:#f4f1e6}}
"""


def esc(value):
    return html.escape(value, quote=True)


def dial_number(value):
    return re.sub(r"[\s().-]", "", value)


def read_contact(path, draft, email_contact_only):
    if path is None and not draft:
        raise ValueError("Supply an operator and support contact with --config, or use --draft.")
    data = json.loads((path or SITE / "contact.example.json").read_text(encoding="utf-8"))
    if (not isinstance(data, dict) or not FIELDS <= data.keys() <= FIELDS | SUPPORT_FIELDS or
            any(not isinstance(value, str) for value in data.values())):
        raise ValueError("Use the fields in contact.example.json.")
    data = {key: data.get(key, "").strip() for key in FIELDS | SUPPORT_FIELDS}
    if not draft:
        if not HOST.fullmatch(data["host"]) or data["host"].endswith((".example", ".invalid", ".test")):
            raise ValueError("Provide the confirmed public DNS hostname.")
        if not data["operatorName"] or not EMAIL.fullmatch(data["supportEmail"]):
            raise ValueError("Provide the confirmed operator name and contact email.")
        if data["privacyEmail"] and not EMAIL.fullmatch(data["privacyEmail"]):
            raise ValueError("Provide a valid privacy contact.")
        if data["host"] == "beyondthisday.cc" and (
            data["supportEmail"] != "support@beyondthisday.cc" or
            data["privacyEmail"] != "privacy@beyondthisday.cc"
        ):
            raise ValueError("Use the studio support and privacy addresses.")
        domain = data["supportEmail"].rsplit("@", 1)[1].lower()
        if domain in {"example.com", "example.net", "example.org"}:
            raise ValueError("Provide an active support mailbox.")
        if email_contact_only:
            if data["supportAddress"] or data["supportPhone"]:
                raise ValueError("Use an email-only config without a street address or phone number.")
        elif not data["supportAddress"] or not PHONE.fullmatch(dial_number(data["supportPhone"])):
            raise ValueError("Provide the public support address and telephone number.")
        datetime.date.fromisoformat(data["privacyEffectiveDate"])
    return data


def page(lang, title, description, body, contact, draft, section=None):
    zh = lang == "zh-Hans"
    brand = "弄影" if zh else "LumaSway"
    support = "支持" if zh else "Support"
    privacy = "隐私政策" if zh else "Privacy"
    other_lang, other_label = ("en", "English") if zh else ("zh-Hans", "简体中文")
    other = f'<a href="{section or "support"}-{other_lang}.html" lang="{other_lang}">{other_label}</a>'
    banner = f'<aside data-draft>{"发布草稿" if zh else "Release draft"}</aside>' if draft else ""
    current = ' aria-current="page"'
    notices = [esc(contact["operatorName"])] if contact["operatorName"] else []
    for key in ("websiteFilingNumber", "appFilingNumber"):
        if contact[key]:
            notices.append(f'<a href="https://beian.miit.gov.cn/">{esc(contact[key])}</a>')
    return (
        f'<!doctype html>\n<html lang="{lang}"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        f'<title>{esc(title)}</title><meta name="description" content="{esc(description)}">'
        f'<link rel="icon" type="image/png" href="favicon.png"><style>{STYLE}</style>'
        f'{"<meta name=robots content=noindex>" if draft else ""}</head><body>'
        f'<nav><a href="./"{current if section is None else ""}>{brand}</a>'
        f'<a href="support-{lang}.html"{current if section == "support" else ""}>{support}</a>'
        f'<a href="privacy-{lang}.html"{current if section == "privacy" else ""}>{privacy}</a>{other}</nav>{banner}'
        f'<main><h1>{esc(title)}</h1>{body}</main><footer>{" ".join(notices)}</footer></body></html>\n'
    )


def build(out, config, draft, local_advisor_only=False, email_contact_only=False, base_path=""):
    contact = read_contact(config, draft, email_contact_only)
    if not BASE_PATH.fullmatch(base_path):
        raise ValueError("Use a site base path such as /LumaSway, without a trailing slash.")
    out.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SITE / "favicon.png", out / "favicon.png")
    privacy_digests = {}
    for locale, lang in LOCALES.items():
        zh = lang == "zh-Hans"
        # These HTML filenames are retained for clients using the previous Pages site.
        policy_source = RELEASE / "LocalAdvisorResources" if local_advisor_only else RESOURCES
        policy_bytes = (policy_source / f"PrivacyPolicy-{lang}.txt").read_bytes()
        privacy_digests[lang] = sha256(policy_bytes).hexdigest()
        policy = policy_bytes.decode("utf-8")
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
        private_contact = esc(contact["privacyEmail"] or email)
        privacy_line = (f'<p><a href="mailto:{private_contact}">{private_contact}</a></p>'
                        if private_contact else contact_line)
        address = contact["supportAddress"]
        phone = contact["supportPhone"]
        dial = dial_number(phone)
        support_details = contact_line
        if address and PHONE.fullmatch(dial):
            support_details = (
                f'<address><p data-support-address>{esc(address)}</p>{contact_line}'
                f'<p><a href="tel:{dial}">{esc(phone)}</a></p></address>'
            )
        support_title = "弄影支持" if zh else "LumaSway Support"
        privacy_title = "弄影隐私政策" if zh else "LumaSway Privacy Policy"
        support_description = (
            "查看弄影的照片导入和 Agent 接入帮助，以及联系支持时需要提供的信息。"
            if zh else "Get help importing photos, connecting Agent and contacting LumaSway support."
        )
        privacy_description = (
            "了解弄影如何在设备上处理照片，以及选择外部 AI 服务时会发送哪些数据。"
            if zh else "Learn how LumaSway handles photos on your device and what it sends when you use an external AI provider."
        )
        support_body = (
            "<p>无法导入时，可从「文件」重试，并确认选中的照片已下载到设备。RAW 无法完整解码时，弄影可能仅提供内嵌预览。</p>"
            "<p>如果当前设备可以解码保留的原片，可在内嵌预览项目的菜单选择「用完整 RAW 创建项目」。已有编辑和历史仍保留在内嵌预览项目中。</p>"
            "<p>如果当前 iOS 无法解码恢复项目中的 RAW，项目仍会保留在「最近项目」。可保存项目副本，再在支持该格式的设备上打开。"
            "如果原片有可读取的相机内嵌预览，也可在提示中选择「创建预览项目」来独立编辑。</p>"
            "<p>从相机导入时，请将 iPhone 与相机连到同一个可信 Wi‑Fi。"
            "如果 Wi‑Fi 断开或地址变了，请重新开启接收，并核对相机 FTP 设置中的主机地址。"
            "如果传输中断，请从相机重发「待重新发送的照片」中列出的文件。若该文件提示空间不足，请先释放 iPhone 存储空间。已接收的照片仍可导入。</p>"
            "<p>使用主动 FTP 时，请允许弄影访问「本地网络」。如需开启权限，可在相机面板点「打开系统设置」。相机提供被动 FTP 时也可切换后重发。</p>"
            if zh else
            "<p>If import fails, try Files and check that the photo is downloaded to the device. Some RAW files may open as an embedded preview.</p>"
            "<p>If your device can decode the preserved original, choose Create Full RAW Project from the embedded preview project’s menu. "
            "The existing edits and history stay with the preview project.</p>"
            "<p>If iOS can’t decode the RAW in a restored project, the project stays in Recents. Save a project copy to open it on a device that supports the format. "
            "If the file has a readable camera preview, choose Create Preview Project in the notice to edit it separately.</p>"
            "<p>To import from a camera, connect the iPhone and camera to the same trusted Wi-Fi network. "
            "If Wi-Fi disconnects or the address changes, start reception again and check the host in your camera’s FTP settings. "
            "If a transfer stops early, resend the file listed under Photos to resend. If the file shows a storage warning, free up space on the iPhone first. "
            "You can still import photos that already finished transferring.</p>"
            "<p>When using active FTP, allow Local Network access for LumaSway. To enable it, tap Open Settings in the camera sheet. "
            "You can also switch to passive FTP if your camera offers it.</p>"
        )
        if local_advisor_only:
            support_description = (
                "查看弄影的照片导入帮助和支持方式。"
                if zh else "Get help importing photos and contacting LumaSway support."
            )
            privacy_description = (
                "了解弄影如何在设备上处理、保存和导出照片。"
                if zh else "Learn how LumaSway processes, stores and exports photos on your device."
            )
            support_body += (
                "<p>如需反馈，请提供 App 版本、iOS 版本和复现步骤。请勿附上私密照片。</p>"
                if zh else "<p>When contacting support, share the app version, iOS version and steps to reproduce. Keep private photos out of the message.</p>"
            )
        else:
            support_body = (
                "<p>中国大陆店面的 iPhone 0.1.2 未开放外部 Agent。以下国内模型说明仅适用于已开放该功能的 0.1.3 及后续版本。请以所在店面的版本和应用内实际可用的选项为准。</p><p>在 iPhone 0.1.4 及后续支持的版本中，打开照片，选择「Agent → 摄影技能」。可先查看步骤，再加入草稿。另起一行添加要求，切换技能时就能保留。加入草稿不会发送请求或附加照片。</p><p>在「风格 → 导入风格」中选择解压后的预设文件。单选可预览，多选会存入风格库。每个 RapidRAW 文件限一套风格，部分 PP3 设置只能近似转换。</p>"
                if zh else
                "<p>In the China mainland storefront, iPhone version 0.1.2 has external Agent connections disabled. The mainland provider options described here apply only to version 0.1.3 or later where enabled. Check the installed version and the options available in your storefront.</p><p>On supported iPhone builds starting with 0.1.4, open a photo and choose Agent → Photo skills. Review the steps and add a draft. Put your own instructions on a separate line to keep them when switching tasks. Adding a draft never sends a request or attaches a photo.</p><p>Open Looks → Import look and choose extracted preset files. Preview one file or select several to save them to the library. Use one look per RapidRAW file. Some PP3 adjustments are approximate.</p>"
            ) + support_body
            support_body += (
                "<p>支持中国大陆 Agent 的版本在大陆店面只显示国内固定模型。请选密钥所属平台，每次发送前检查接收方与附件。允许预览后仍需手动附图。商店地区无法确认时仍可在本机调色。</p>"
                "<p>在提供 OpenRouter 的其他店面，授权码过期时，请返回「设置」重新授权。将新授权码粘贴到 App 验证，点「保存」后再使用。</p>"
                "<p>如需反馈，请提供 App 版本、iOS 版本和复现步骤。请勿附上私密照片或 API 密钥。</p>"
                if zh else
                "<p>In versions with mainland Agent support, the mainland storefront offers fixed domestic models. Choose the issuer of your API key and review each recipient and attachment. Enabling previews still requires attaching an image manually. Local edits work even if the storefront is unknown.</p>"
                "<p>On other storefronts that offer OpenRouter, if your authorization code expires, authorize again in Settings. Paste and verify the new code in the app, then tap Save.</p>"
                "<p>When contacting support, share the app version, iOS version and steps to reproduce. Keep private photos and API keys out of the message.</p>"
            )
        for section, title, description, body in [
            ("support", support_title, support_description, support_body + support_details),
            ("privacy", privacy_title, privacy_description, "".join(sections) + privacy_line),
        ]:
            (out / f"{section}-{lang}.html").write_text(
                page(lang, title, description, body, contact, draft, section), encoding="utf-8"
            )
    description = "照片调色、滑动对比与版本管理。"
    body = f'<p>{description}</p><p lang="en">Photo editing with reviewable suggestions.</p>'
    (out / "index.html").write_text(
        page("zh-Hans", "弄影 · LumaSway", description, body, contact, draft), encoding="utf-8"
    )
    (out / "health.json").write_text(json.dumps({
        "app": "com.lumasway.ios", "schemaVersion": 1, "draft": draft, "host": contact["host"],
        "basePath": base_path,
        "appFilingNumber": contact["appFilingNumber"], "privacyPolicySha256": privacy_digests,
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
    parser.add_argument("--local-advisor-only", action="store_true", help="Use the privacy and help content for the AppStore build.")
    parser.add_argument("--email-contact-only", action="store_true", help="Publish only the confirmed support email.")
    parser.add_argument("--base-path", default="", help="Public path prefix when the site is hosted below the domain root.")
    args = parser.parse_args()
    try:
        build(args.out, args.config, args.draft, args.local_advisor_only, args.email_contact_only, args.base_path)
    except (OSError, ValueError) as error:
        parser.error(str(error))
