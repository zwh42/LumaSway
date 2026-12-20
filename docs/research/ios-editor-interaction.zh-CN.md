# iPhone 修图交互调研

2026-12-16 · [English](ios-editor-interaction.md) · [交互设计](../planning/ios-app-design.zh-CN.md)

这次围绕三个动作看评论：怎样开始修一张照片，怎样精调，换工具后怎样找回改动。选读英国区 Lightroom 和中国区其余三款应用的 iPhone 评论，并对照官方说明与外部评测。评论只代表个别用户和当时的版本，早期评测用于理解操作思路。这里没有对投诉比例、当前故障率或产品优劣做排名。

| 应用 | 用户反馈与操作依据 | 弄影的做法 |
| --- | --- | --- |
| Lightroom 移动版 | [App Store](https://apps.apple.com/gb/app/lightroom-video-photo-editor/id878783582?platform=iphone&see-all=reviews) 有人认可易用性和精调空间，也有人很在意熟悉的预设入口能否保留。[TechRadar](https://www.techradar.com/pro/software-services/adobe-lightroom-mobile-2024-review) 介绍了基于滑杆的精调。[官方曲线说明](https://helpx.adobe.com/lightroom/mobile/adjust-light-and-color/adjust-tonal-range-using-curve.html) 支持点按加点、拖动和双击删除，[手势指南](https://helpx.adobe.com/lightroom/mobile/get-started/gesture-controls-in-lightroom-for-mobile.html) 介绍了双击滑块复位。 | 直接在图上拖点，保留垃圾桶入口。双击数字复位单项，降低拖滑杆时误触的概率。「完成」保存最新参数，后台刷新预览时按钮保持稳定。 |
| 醒图 | [App Store](https://apps.apple.com/cn/app/%E9%86%92%E5%9B%BE-%E5%85%A8%E8%83%BD%E4%BF%AE%E5%9B%BE%E7%A5%9E%E5%99%A8/id1500526240?platform=iphone&see-all=reviews) 有人喜欢批量处理，也有关于等待、崩溃后丢失调整的反馈。[36氪体验文章](https://ai.36kr.com/note-detail/3568010593722010) 展示了按任务组织的修图入口。 | 把常用的单张导入放在顶部，批量导入、文件、无线导入和更多操作排在下方。相机与其他设备共用无线导入。切换手动工具保留本轮操作，尚未实现异常退出后恢复未保存草稿。 |
| 泼辣修图 | [App Store](https://apps.apple.com/cn/app/%E6%B3%BC%E8%BE%A3/id988173374?platform=iphone&see-all=reviews) 有人认可易用性，也有人提到裁切和改色之间切换后结果变化、熟悉的工具难找。[少数派早期评测](https://sspai.com/post/30455) 介绍了调节与历史操作。 | 在「已调整」查找本轮参数，切换工具无需丢弃预览。点「完成」只增加一个版本，整轮可以一次撤销。 |
| Snapseed | [App Store](https://apps.apple.com/cn/app/snapseed-%E4%BF%AE%E5%9B%BE%E5%B7%A5%E5%85%B7/id439438619?platform=iphone&see-all=reviews) 有人喜欢工具丰富、操作简单，也有用户反映局部调整在导出时丢失。[Android Central](https://www.androidcentral.com/apps-software/google-revived-snapseed-ios-android-is-next) 介绍了 iOS 快速访问常用工具的方式。 | 保留曝光、冷暖、曲线、裁切快捷栏和收藏。这次真机测试发现横屏时控件被挤出屏幕，因此改为照片与工具并排，曲线的手势区域独立于滚动面板。 |

## 复核路径

1. 选一张照片，调对比度，切到冷暖，再从「已调整」回到对比度。双击读数，冷暖应保留。点「完成」，历史只增加一个版本。
2. 点曲线中部直接拖动，松手后再拖、穿过相邻点、反向拖动。双击内部点删除。RGB 和各通道共享草稿，每条曲线最多 32 点，含两个固定输入端点。
3. 横过手机，确认照片、数值、曲线和「完成」均可触达。回到首页，确认可以直接进入无线接收设置。接收只适用于同一可信网络内的 FTP 发送端。

[真机验证记录](../planning/ios-verification.md)
