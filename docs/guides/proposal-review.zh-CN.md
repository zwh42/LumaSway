# 复测候选与定向微调

[English](proposal-review.md) · [AI 接入和发送范围](ai-providers-and-subscriptions.zh-CN.md) · [验收记录](../planning/proposal-review-verification.md)

## 从一张夜景开始

1. 在 Mac 或 iPhone 打开照片，进入 Agent 的「保护点」。点一下灯牌选择「保留高光」，点灰墙选择「保持中性」，再给人物选「提亮主体」。最多四处。Mac 还可以带入画布固定取样点。基准是已应用的版本，切换照片或版本后请重新标记。保护点用于核对效果，不会建立局部蒙版。
2. 可选「摄影技能」并编辑草稿。用「新建个人技能」保存最多 1500 字的本机指令，例如「保留街灯暖色。若灰墙偏色，先减小全局色温变化」。技能按文字处理，保存或选择不会发起请求。请勿写入密钥。
3. 生成或导入候选，展开「本机复测」。切换单项或强度会重新计算。读数对应当前启用项。若出现「试用建议强度」，点它可查看力度较小的版本，再拉回原强度即可比较。预览不写历史。
4. 如需再问模型，点「根据复测起草微调」或用「指定微调目标」选一个点或参数。检查接收方及草稿中的意图、有效数值目标、前后读数和保护点坐标。指定范围是给模型的指示，请再核对返回的全部操作。曲线、蒙版等复合值不会复制进数值表。需要发图时重新选择。手动发送才会再请求一次，可能计费。手机需已连接可用模型。离线规则仅支持已有规则覆盖的意图。
5. 展开新方案看微调前后的数据。可在同一照片、同一版本的对话中重新预览旧方案。服务超时不会提交。最终应用只写一步，可撤销。大幅变化或保护点问题需要另行确认。改变强度或操作后旧确认失效。

保护点默认仅留在本机。打开「将位置与目标加入文字草稿」、主动起草复测微调或允许外部窗口控制时，对应文字或复测数据可以包含位置。发送前可在文字草稿中删除。没有自动追问或附图。

## 测量规则

CLI 和原生接口从当前配方渲染最长边 512 像素的 sRGB 分析图。检查的是输出预览。它不能判断传感器是否已过曝，也不代表全分辨率色域校验。下列阈值是检查提示，雪景、霓虹与剪影仍需目视判断。

- 相对已应用版本，亮度 >0.97 的近白面积或 <0.02 的近黑面积增加超过 1 个百分点，或 HSV 饱和度 >0.85 且明度 >0.35 的面积增加超过 2 个百分点时提示风险。成片分析的 overClipRatio 为另一种口径。
- 每个点取当前画面宽高各 3% 的区域，读 D65 Lab。构图、镜头参数或边框改变时停用逐点比较，避免把另一片区域误判为达标。
- GUI 额外确认按实际生效差值判断。包括曝光超过 2 EV、阴影超过 55、冷暖超过 45、色温超过 2000 K（缺省按 5500 K 估算）、裁切面积低于原来的 55%、改动已有局部图层、点未达标或无法对应。
- 若有新增画面风险或点未达标，依次试当前强度的 75%、50%、25%，只建议消除画面风险且满足所有点的首个非空调整。构图、局部、修复和外观类变化不参加试算。建议强度仍须经过应用检查。

| 目标 | 触发复核的条件 |
| --- | --- |
| highlights 保留高光 | 新 L* >96 且升幅 >1 |
| neutral 保持中性 | Lab 色度增长 >3 |
| brighten 提亮主体 | L* 升幅 <2 |
| shadows 保持暗部 | L* 变化绝对值 >6 |
| color 保留颜色 | ΔE00 >6 |
| skin 保护肤色 | 固定 L* 后 ΔE00 >4 或 L* 变化绝对值 >12。由用户标记，不凭橙色自动识别人脸 |

## CLI 与 MCP

以已创建的 scene.photoproj 为例，坐标以当前画面左上角为原点，范围 0 到 1。示例使用离线规则，可重复检查数据流。换用外部服务前请阅读接入指南。

```sh
printf '%s\n' '[{"x":0.5,"y":0.5,"goal":"color"}]' > points.json
printf '%s\n' '保留灯牌层次，轻提暗部。' > night.md
lumasway ai plan --profile mock --project scene.photoproj --prompt '提亮暗部' --skill-file night.md --points points.json --out first.json --json
lumasway review-plan --project scene.photoproj --plan first.json --strength 0.8 --points points.json --json
lumasway ai plan --profile mock --project scene.photoproj --prompt '只减小阴影调整' --refine first.json --strength 0.8 --points points.json --out second.json --json
```

有操作时 ai plan 返回 result.review，输出文件只含方案。普通 --points 仅本机复测。明确使用 --refine 会将复测摘要、数值目标和所选点加入请求，另存到新文件。--skill-file 读取 UTF-8 文字。MCP 的 review_plan 接收 project、plan 对象、strength 和 points 数组。读取 risks、confirm、checks、comparable 和 alternative。项目级写入命令独立授权，不弹出 GUI 确认，宿主应先核对并获得同意。

## 从外部工具送入预览

两端都可粘贴含 operations 的 JSON。iPhone 走文字教程，示例如下。导入时舍弃对方的照片标识和版本，在本机重新校验。

```json
{"operations":[{"op":"set","id":"light.exposure","value":0.3}]}
```

独立发行的 Mac 版还可在「窗口协作」选择只接收一次预览，或允许同一用户的本机工具控制候选，最长 10 分钟。会话码只交给可信本地客户端，避免放入模型提示、日志或命令历史。使用 lumasway window --request - --json 从标准输入读取一个对象，或在完整版 MCP 调用 window_agent。先传 session 和 action=state 取得 assetId 与 baseRevision。stage 附上这两项、operations 和可选 strength（大于 0 且不超过 1）。单次投递成功即关闭通道。

控制模式可再发 review、strength、discard 或 apply，均需带原照片标识与版本。apply 只请求用户在 Mac 上确认。stop 仅需会话码和动作。窗口中可随时停止或接手预览。该通道不返回原片、路径或凭据。控制模式下客户端可读取点位和复测数值。iPhone 和 Mac 商店版没有此本机窗口通道。
