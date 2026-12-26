#!/usr/bin/env python3
"""Add the Mac pages and platform links to a staged LumaSway support site."""
import argparse
import html
from pathlib import Path
import runpy

RELEASE = Path(__file__).resolve().parent.parent
IOS = RELEASE.parents[1] / "Apps/iOS/Release/site/build.py"
SUPPORT_EMAIL = "support@beyondthisday.cc"
PRIVACY_EMAIL = "privacy@beyondthisday.cc"
SUPPORT = {
    "en": [
        ("Start with a photo",
         "Choose File → Open Sample Photo to try the editor, or press ⌘O to open one of your own. "
         "To review several photos, use Import Photos, click the heart on a favorite, then open Picks."),
        ("Find a missing original",
         "Import Photos leaves files in place. Reconnect the drive, make sure the original is downloaded, "
         "and select the photo or its folder again if macOS needs permission. If you moved a file, restore it "
         "to its previous location before reopening a linked project."),
        ("Edit and export",
         "Press ⌘L in the editor to try the on-device photo advisor. Review the suggested changes before applying them. "
         "Press ⌘E to export and select a writable destination. RAW support varies by camera and file format. "
         "An embedded preview uses the image stored by the camera and may have fewer pixels than the original."),
        ("Photo skills and presets in 0.5.0",
         "Press ⌘L and choose Photo skills. Review the steps and add a draft. Put notes on a separate line to keep them when changing tasks. "
         "For preset import, press ⌘3 and open Preset. Choose extracted files. A single file opens a preview and multiple files go into the library. "
         "Use one look per RapidRAW file. Some PP3 adjustments are approximate."),
        ("Contact support",
         "Include the LumaSway version, macOS version and steps to reproduce the problem. "
         "For RAW issues, include the camera model and file extension. Please omit private photos and file paths."),
    ],
    "zh-Hans": [
        ("从一张照片开始",
         "在「文件」菜单选择「打开示例照片」试用暗房，或按 ⌘O 打开自己的照片。"
         "想从多张照片中选片，可用「导入照片」，给喜欢的照片点爱心，再打开「已选照片」。"),
        ("找不到原片时",
         "「导入照片」会将原片留在原处。请重新连接存储设备，确认原片已下载到本机。"
         "如果 macOS 需要再次授权，请重新选择照片或所在的文件夹。如果移动过原片，请把它放回原位置再打开引用该文件的项目。"),
        ("调整与导出",
         "在暗房按 ⌘L 打开本机照片顾问，预览建议后再决定是否应用。按 ⌘E 导出，选择可写入的位置。"
         "RAW 支持取决于机型和文件格式。内嵌预览使用相机存入文件的预览图，像素数可能低于原片。"),
        ("0.5.0 的摄影技能与预设",
         "按 ⌘L 选择「摄影技能」，先看步骤，再加入草稿。另起一行填写补充要求，切换技能时会保留。"
         "按 ⌘3 打开「预设」，选择解压后的文件。单选可预览，多选会存入风格库。每个 RapidRAW 文件限一套风格，部分 PP3 设置只能近似转换。"),
        ("联系支持",
         "请提供弄影版本、macOS 版本和问题复现步骤。如果 RAW 打开失败，请一并提供相机型号和文件扩展名。"
         "请勿发送私密照片或文件路径。"),
    ],
}


def sections_html(sections):
    return "".join(f"<h2>{html.escape(title)}</h2><p>{html.escape(body)}</p>"
                   for title, body in sections)


def build(site, check=False):
    # Use the existing site's layout and type scale. No iPhone-only content or filing is copied.
    page = runpy.run_path(str(IOS))["page"]
    contact = {"operatorName": "Wenhao Zhao", "appFilingNumber": "", "websiteFilingNumber": ""}
    output = {}
    for lang, support in SUPPORT.items():
        zh = lang == "zh-Hans"
        text = (RELEASE / f"PrivacyPolicy-{lang}.txt").read_text(encoding="utf-8")
        if PRIVACY_EMAIL not in text:
            raise ValueError(f"Confirm the public contact in PrivacyPolicy-{lang}.txt.")
        policy = sections_html(block.split("\n", 1) for block in text.strip().split("\n\n"))
        for section, body in [("support", sections_html(support) + f"<p>{SUPPORT_EMAIL}</p>"), ("privacy", policy)]:
            email = PRIVACY_EMAIL if section == "privacy" else SUPPORT_EMAIL
            filename = f"{section}-{lang}.html"
            root = site / filename
            original = root.read_text(encoding="utf-8")
            if (original.count("<main>") != 1 or f'mailto:{email}' not in original
                    or "data-draft" in original or f'<html lang="{lang}">' not in original):
                raise ValueError(f"Check the published iPhone page, language and public email at {root}.")
            label = ("支持" if zh else "Support") if section == "support" else ("隐私政策" if zh else "Privacy Policy")
            mac_label = f"Mac 版{label}" if zh else f"Mac {label}"
            ios_label = f"iPhone 版{label}" if zh else f"iPhone {label}"
            # Keep the existing public URLs and iPhone policy text, even on repeated builds.
            switch = f'<p data-platform="ios">iPhone · <a href="mac/{filename}">{mac_label}</a></p>'
            if 'data-platform="ios"' in original and switch not in original:
                raise ValueError(f"Review existing platform navigation in {root}.")
            output[root] = original if switch in original else original.replace("<main>", "<main>" + switch)
            title = f"弄影 {mac_label}" if zh else f"LumaSway for Mac · {label}"
            intro = f'<p data-platform="mac">Mac App Store · <a href="../{filename}">{ios_label}</a></p>'
            body = body.replace(email, f'<a href="mailto:{email}">{email}</a>')
            description = support[0][1] if section == "support" else text.splitlines()[1]
            mac = page(lang, title, description, body, contact, False, section)
            output[site / "mac" / filename] = (
                mac.replace('href="./"', 'href="../"').replace('href="favicon.png"', 'href="../favicon.png"')
                .replace("<main>", "<main>" + intro)
            )

    for path, document in output.items():
        if check:
            if path.read_text(encoding="utf-8") != document:
                raise ValueError(f"Page differs from expected output at {path}.")
        else:
            path.parent.mkdir(exist_ok=True)
            path.write_text(document, encoding="utf-8")
        print(path.relative_to(site))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", required=True, type=Path, help="Existing staged Pages root.")
    parser.add_argument("--check", action="store_true", help="Compare staged pages without writing.")
    args = parser.parse_args()
    try:
        build(args.site, args.check)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
