# Editing photos on iPhone

2026-12-16 · [简体中文](ios-editor-interaction.zh-CN.md) · [Interaction design](../planning/ios-app-design.md)

We sampled UK iPhone reviews for Lightroom and mainland China iPhone reviews for the other three apps. We compared them with product documentation and independent coverage. Individual experiences can reflect older versions. These observations do not measure issue frequency or rank apps.

| Editor | Feedback and reference | Decision for LumaSway |
| --- | --- | --- |
| Lightroom mobile | [App Store](https://apps.apple.com/gb/app/lightroom-video-photo-editor/id878783582?platform=iphone&see-all=reviews) reviewers value ease of use, fine control and continued access to presets. [TechRadar](https://www.techradar.com/pro/software-services/adobe-lightroom-mobile-2024-review) describes slider controls. Adobe documents [adding, dragging and double-tapping points](https://helpx.adobe.com/lightroom/mobile/adjust-light-and-color/adjust-tonal-range-using-curve.html) and [resetting a slider](https://helpx.adobe.com/lightroom/mobile/get-started/gesture-controls-in-lightroom-for-mobile.html). | Drag directly on the graph. Keep a visible delete button alongside double-tap. Double-tap the number to reset one value. Save the latest parameters independently of preview refreshes. |
| Xingtu | [App Store](https://apps.apple.com/cn/app/%E9%86%92%E5%9B%BE-%E5%85%A8%E8%83%BD%E4%BF%AE%E5%9B%BE%E7%A5%9E%E5%99%A8/id1500526240?platform=iphone&see-all=reviews) reviewers mention convenient batch editing, waiting and losing changes after crashes. [36Kr](https://ai.36kr.com/note-detail/3568010593722010) shows task-specific entry points. | Put individual import in the center with Files and Batch import on either side. Provide a separate wireless shortcut. Preserve a draft across tool switches. Recovery of unsaved drafts after crashes remains outside this change. |
| Polarr | [App Store](https://apps.apple.com/cn/app/%E6%B3%BC%E8%BE%A3/id988173374?platform=iphone&see-all=reviews) feedback includes ease of use, difficulty finding familiar tools and changes in color after cropping. [An early SSPAI review](https://sspai.com/post/30455) discusses controls and history. | Show pending changes under Edited. Switch tools without a discard prompt. Save the whole adjustment in one undoable revision. |
| Snapseed | [App Store](https://apps.apple.com/cn/app/snapseed-%E4%BF%AE%E5%9B%BE%E5%B7%A5%E5%85%B7/id439438619?platform=iphone&see-all=reviews) reviews praise the accessible toolset and report lost local edits on export. [Android Central](https://www.androidcentral.com/apps-software/google-revived-snapseed-ios-android-is-next) describes quick access to favorite tools on iOS. | Keep shortcuts and stars. Our device test exposed clipped landscape controls, so we put adjustments next to the photo. Keep curve gestures outside scrolling controls. |

## Walkthrough

1. Adjust Contrast, switch to Warmth and revisit Contrast under Edited. Double-tap its value. Warmth should remain. Tap Done and check for one revision.
2. Add and drag a point, lift and drag again, cross a neighbor, reverse and double-tap to delete. RGB and individual channels share a draft. Each curve can contain 32 points including two fixed-input endpoints.
3. Rotate the phone and check that controls and Done are reachable beside the photo. Return to the library and open Wireless import. It requires an FTP sender on the same trusted network.

[Device verification](../planning/ios-verification.md)
