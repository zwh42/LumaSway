# 弄影调色第一性原理指南：从光学感知、主观风格到精确参数的完整拆解

[English](color-grading-first-principles.md) · [返回中文主页](../../README.zh-CN.md) · [调色知识库 JSON](../../knowledge/grading-styles.json) · [Agent 技能说明](../../skills/lumasway/SKILL.md)

> **文档定位（双受众核心文档）**
> 1. **给人类摄影爱好者与专业玩家学习**：不背「神秘参数表」，从光线物理、人眼感知与美术配色出发，理解每一个滑块为什么存在、何时该动、何时绝不能动。
> 2. **给内置 AI 与外部 Agent 决策**：提供可验证的统计阈值、固定推理顺序、参数护栏与「主观风格词到精确 LumaSway 参数」的确定性拆解协议，避免 Agent 盲目堆砌滑块或套用不匹配当前照片直方图的预设。

---

## 一、第一性原理：为什么这样调有效，那样调会「翻车」

所有修图软件表面上都是几十个滑块，底层却只受 **三条物理与生理定律** 约束。理解这三条，就能看透几乎所有风格化调色。

### 1.1 光子是线性的，人眼是对数的（线性光域 vs. 显示域）

- **传感器端**：相机 CMOS 接收到的光子数量与像素值成线性正比（曝光增加 `+1.0 EV` = 光量严格翻倍 `× 2.0`）。
- **人眼端**：根据韦伯-费希纳定律（Weber-Fechner Law），人眼对亮度变化的感知接近对数（大约 `γ ≈ 2.2`）。物理上亮度只占 `18%` 的灰卡，在人眼里正好位于纯黑与纯白的视觉中点（中灰 Zone V）。
- **对 LumaSway 引擎与调色的直接推论**：
  - **曝光（`light.exposure`）、白平衡（`color.temperature` / `color.tint`）、高光/阴影恢复、去雾、清晰度/锐化** 必须在 **Linear Rec.2020 线性光域** 计算，否则加减曝光会伴随严重的色相偏移，锐化会在暗部产生假白边。
  - **8 色 HSL、三段色彩分级（Color Grading）、四通道色调曲线、3D LUT、褪色/颗粒** 应在 **感知均匀的显示域（sRGB / Display P3）** 执行，才能符合人类大脑对「红橙黄绿青蓝紫」与「暗部抬黑」的直觉。

### 1.2 明度优先于色度（Luminance First, Chroma Second）

- 人类视网膜中负责空间细节与明暗对比的通路分辨率远高于色彩通路（这也是视频编码敢用 4:2:0 压缩色度而不压缩亮度的生理原因）。
- **核心推论**：**影调（黑白灰关系）是照片的骨架，色彩只是附着在骨架上的皮肤。**
  - 一张曝光发闷、黑白场未锚定的照片，无论怎样拉高饱和度或套 LUT，观感都会「发脏、廉价」。
  - 同一张照片，只要把黑位踩实、中间调反差拉开、高光留出呼吸感，哪怕几乎不加饱和度，也会立刻显得「通透、立体」。
  - 这一原则在风光摄影师 Thomas看看世界（储卫民）的后期体系、视觉艺术家 JustYøu 的「影调定骨架、色彩定基调、风格塑灵魂」方法论，以及影视调色经典教材 *Color Correction Handbook*（Alexis Van Hurkman）的「Primary Contrast 先于 Primary Color Balance」中高度一致。

### 1.3 视觉引力与色彩拮抗（人眼看什么、怕什么）

1. **视觉引力三要素**：观众的眼睛会不受控制地优先看向画面中 **最亮、反差最高、饱和度最突出** 的区域。因此，调色不仅是「好看」，更是用明度与饱和度的「加减法」把视线引导到主体上，把无关背景压暗、降饱和、统色相。
2. **色彩拮抗轴（Opponent Process）**：人眼神经通过两对拮抗通道感知白平衡：
   - **蓝—黄轴（`color.temperature` 色温）**：偏向自然光照变化（晴空阴影偏蓝、夕阳烛光偏黄），人眼对这一轴的审美宽容度较高，常用来定整体冷暖情绪。
   - **绿—品红轴（`color.tint` 色调）**：常见于荧光灯/LED 偏色或劣质镀膜；人眼对肤色发绿极其敏感。除非刻意营造港风荧光灯/赛博氛围，否则 `color.tint` 应保持克制（通常 `±12` 以内）。

---

## 二、把「感觉」翻译成数字：直方图、分区曝光与影调象限

新手看图容易被环境光和屏幕亮度欺骗，而 AI Agent 看统计数据更需要客观坐标系。LumaSway 在 `inspect --include-stats` 中输出的 `ImageStats` 就是 Ansel Adams（安塞尔·亚当斯）分区曝光系统（Zone System）的数码化表达。

### 2.1 亚当斯分区（Zone 0–X）与 LumaSway 统计字段映射

| 分区（Zone） | 视觉含义 | sRGB 亮度区间 | LumaSway 观测指标 | 调色策略与对应参数 |
| :--- | :--- | :--- | :--- | :--- |
| **Zone 0–I** | 死黑，无纹理 | `0.00 – 0.05` | `shadowClipRatio`（`<0.02` 像素占比）、`lumaP05` | 电影硬调允许 `1%–3%` 极暗锚点；人像/空气感需防死黑，用 `light.blacks` / `effects.fade` 抬起 |
| **Zone II–III** | 深暗部，保留质感纹理（暗岩石、黑发、树影） | `0.05 – 0.25` | `lumaP05` 至 `lumaP25` | 用 `light.shadows` 打开层次；用 `grading.shadows` 注入情绪冷暖 |
| **Zone IV–VI** | 中间调骨架（中灰 `18%`、绝大多数肤色、建筑立面） | `0.25 – 0.70` | `lumaP50`（健康曝光基准 `0.38–0.56`） | 主体亮度由 `light.exposure` 定基准，立体感由 `light.contrast` / `light.clarity` / `curve.master` 塑造 |
| **Zone VII–VIII** | 有纹理的高光（云层、白雪、婚纱、受光面皮肤） | `0.70 – 0.94` | `lumaP75` 至 `lumaP95` | 通透感与层次的关键带；过曝前用 `light.highlights` 负向拉回，用 `light.whites` 控制通透上限 |
| **Zone IX–X** | 刺眼高光、光源本体、死白溢出 | `0.94 – 1.00` | `highlightClipRatio`（`>0.97` 像素占比） | 除太阳/路灯芯外，重要区域不可进入此区；`highlightClipRatio > 0.04` 触发高光抢救 |

### 2.2 影调四象限：用两个维度定义任意情绪

任何主观风格词，第一步都可以落在 **明暗基准（高调 / 中调 / 低调）** 与 **反差跨度（硬调 / 软调）** 构成的平面上：

| 影调象限 | 直方图特征 | 典型心理情绪 | LumaSway 参数骨架 |
| :--- | :--- | :--- | :--- |
| **高调 + 软调**（亮且柔和） | 峰在右侧（`p50 ≈ 0.55–0.68`），黑位抬起，无死黑 | 日系空气感、清透、治愈、温柔 | `exposure +0.25~+0.60`, `highlights -15~-35`, `shadows +25~+45`, `contrast -10~-20`, `fade 5~14` |
| **高调 + 硬调**（亮且锐利） | 峰偏右但黑场扎实，中高反差 | 商业时尚、明快夏日光影、极简建筑 | `exposure +0.20~+0.40`, `whites +15~+30`, `blacks -10~-20`, `contrast +15~+25`, `clarity +10~+20` |
| **低调 + 硬调**（暗且戏剧） | 峰在左侧（`p50 ≈ 0.22–0.36`），高光局部跳跃 | 城市黑金、冰岛冷峻、赛博夜景、硬核黑白 | `exposure -0.15~-0.45`, `blacks -15~-35`, `contrast +18~+35`, `dehaze +15~+30`, `vignette -18~-32` |
| **低调 + 软调**（暗且克制） | 峰偏左，暗部被雾化抬灰，高光温和压低 | 王家卫胶片情绪、油画暗调、北欧阴郁、复古人像 | `exposure -0.10~-0.30`, `highlights -25~-45`, `contrast -5~+10`, `fade 10~22`, `clarity -8~+5` |

### 2.3 「通透感」的第一性原理拆解

很多用户说「照片发灰、不够通透」，新手常误以为「拉高曝光 + 拉高饱和度 = 通透」，结果画面泛白刺眼。真正的通透感由 **四个可量化的物理条件** 决定：

1. **动态范围撑开（干净的黑白场）**：`lumaP95 - lumaP05` 过窄（`< 0.45`）必显发灰；应轻压 `light.blacks`（`-8` 到 `-22`）并轻提 `light.whites`（`+8` 到 `+22`），而非单纯拉曝光。
2. **剔除大气灰雾**：逆光、雾霾或镜头眩光在暗部叠加了一层均匀白纱；使用 `light.dehaze`（`+10` 到 `+28`）扣除物理灰雾偏移。
3. **中频反差与边界清晰**：适度提升 `light.clarity`（`+8` 到 `+20`，风景/建筑）或 `light.texture`（`+6` 到 `+15`，保留细纹不生光晕）。
4. **色彩洁净（减法优于加法）**：画面同时存在 5–6 种高饱和杂色时，大脑会感觉「浑浊、不透气」；通过 HSL 压低非主色饱和度，画面反而立刻通透。

---

## 三、色彩功能学与配色原理：告别凭感觉乱拉色块

借鉴平面设计与 Thomas看看世界《浅谈主色调、聚焦色和辅助色理论在摄影后期中的应用》的核心框架，一张色彩高级的照片绝不是「每种颜色都好看」，而是 **让不同颜色各司其职**。

### 3.1 三大色彩功能角色（Dominant / Focal / Subordinate）

1. **主色调（Dominant Color，约占画面 60%–70%）**
   - **作用**：决定整张照片的环境温度与情绪底色（冷峻的青蓝、温暖的琥珀、复古的暗绿）。
   - **LumaSway 实现路径**：先用 `color.temperature` / `color.tint` 定整体偏向，再用 `grading.shadows` / `grading.midtones` 统一大面积环境光，最后在 HSL 中把邻近杂色的 **色相（Hue）向主色调靠拢**。
2. **聚焦色 / 点缀色（Focal / Accent Color，约占画面 5%–15%）**
   - **作用**：打破主色调单调感，充当视觉中心（例如冰蓝雪山里的红帐篷、青绿夜景里的暖黄路灯与皮肤、冷灰街道上的橙色出租车）。
   - **LumaSway 实现路径**：在 HSL 面板中，**保持或轻提聚焦色的 `sat` 与 `lum`**，同时将与之竞争的无关色带降饱和。
3. **辅助色（Subordinate Color，约占画面 15%–30%）**
   - **作用**：做过渡缓冲，并保留人类对真实世界的信任锚点（例如自然树叶的绿、真实肤色的橙黄、天空的蓝）。
   - **LumaSway 实现路径**：轻度降饱和（`-10` 到 `-35`）避免抢戏，但绝不随意把辅助色扭曲成违背常识的怪色。

### 3.2 四种可落地的经典配色结构

| 配色模型 | 色轮关系 | 典型视觉效果 | LumaSway 核心控色手法 |
| :--- | :--- | :--- | :--- |
| **互补色冷暖对比** | 约 `180°`（如青蓝 `205°` vs. 暖橙 `32°`） | 立体感与戏剧张力最强（好莱坞电影、城市黑金、雪山日落） | `grading.shadows.hue = 200~215`, `grading.highlights.hue = 30~45`; HSL 收敛蓝青与橙黄，压低紫/品红/杂绿 |
| **邻近色统一** | 约 `30°–60°`（如黄绿 + 森林绿 + 青绿，或红 + 橙 + 金） | 柔和、沉浸、油画感、森系/秋日叙事 | 在 HSL 中把相邻色带的 `hue` 朝中心色偏移（如 `hsl.yellow.hue -20`, `hsl.green.hue +20`），压制对立色 |
| **单色 + 单点缀** | 整体低饱和冷灰/暖棕 + 1 个高辨识度色相 | 极简、杂志感、都市孤独感（莫兰迪 / 黑金） | 整体 `color.saturation -15~-30` 或 HSL 压低 6–7 个色带，只留 `orange` 或 `red` 保持正饱和 |
| **纯黑白单色** | 去除色相与饱和度，纯靠明度反差说话 | 纪实、建筑几何、情绪肖像 | `color.saturation = -100`；此时 **HSL 的 `lum` 仍可等效为黑白滤镜**（降 `hsl.blue.lum` 压暗蓝天，提 `hsl.orange.lum` 提亮人脸） |

### 3.3 不可逾越的红线：肤色保护与颜色洁净

- **肤色色相带**：无论不同人种或光照，健康人类肤色在色轮上高度集中在 **`20°–45°`（橙色为主，略带红与黄）**，对应 LumaSway 的 `hsl.orange` 与 `hsl.red`。
- **操作铁律**：
  - 给画面做冷调（降低 `color.temperature` 或给暗部加青 `grading.shadows.hue ≈ 200°`）时，如果画面含有人像，**必须检查 `hsl.orange`**：通常微提 `hsl.orange.lum`（`+5` 到 `+15`）令肤色通透，同时避免 `hsl.orange.sat` 超过 `+15`（防蜡黄/猪肝色）或跌破 `-20`（防死灰）。
  - 想让天空更深邃、更具质感时，**优先降低 `hsl.blue.lum`（`-15` 到 `-35`）与 `hsl.aqua.lum`**，而不是暴拉 `hsl.blue.sat`——暴拉蓝色饱和度会产生廉价的「阿凡达蓝」和色彩断层。

---

## 四、标准 6 步后期工作流与 LumaSway 精确渲染管线

综合 Great Big Photography World 的 12 步实操流程、Alexis Van Hurkman 的一级/二级调色顺序、JustYøu 的三层体系，以及 LumaSway Rust 内核（`crates/lumasway-imaging`）的 **真实数学执行顺序**，无论人类还是 Agent 都应按以下 6 步推进，而不是来回打架：

```text
[用户操作思维顺序]                         [LumaSway 引擎实际像素管线]
1. 构图校正 (Geometry)          ──────►   Stage D: 旋转 / 拉直 / 翻转 / 裁切
2. 影调骨架 (Primary Tone)      ──────►   Stage A1 (Linear Rec.2020): 曝光 -> 高光/阴影 -> 白/黑/去雾 -> 对比度
3. 白平衡与基础纯度 (Primary WB) ──────►   Stage A2 (Linear Rec.2020): 色温/色调 -> 自然饱和度/饱和度
4. 质感与微反差 (Spatial Detail) ──────►   Stage B (Linear Rec.2020): 清晰度 / 纹理 / 锐化 / 降噪
5. 色彩角色与氛围 (Secondary)    ──────►   Stage C (Display sRGB/P3): 8 色 HSL -> 三段色彩分级 -> 4 通道曲线 -> 3D LUT
6. 暗房收尾 (Finishing)          ──────►   Stage C尾: 褪色 (Fade) -> 暗角 (Vignette) -> 颗粒 (Grain)
```

> **为什么顺序如此关键？**
> - **先修构图（拉直地平线 `geometry.straighten`、裁切干扰边缘）**：边缘大面积过曝天光或杂物一旦裁掉，整张图的直方图和视觉重心就会改变。
> - **先影调、后白平衡、再二级 HSL**：因为高光溢出或暗部死黑会扭曲人眼对色相的判断；而白平衡歪了（整体偏黄/偏蓝），你在 HSL 里辛辛苦苦调好的绿色和肤色一旦回改白平衡就会全盘漂移。
> - **最后加褪色、暗角、颗粒**：这些是「封层质感」。如果在最前面就拉高 `effects.fade`，会掩盖真实的黑位判断。

---

## 五、从主观风格到具体参数：五层「抽丝剥茧」拆解实战

要把一句模糊的主观需求（例如「想要清透一点的日系胶片感」或「来点王家卫的港风氛围」）变成可执行、可解释的参数，必须经过 **五层推导**：

1. **L1 主观意图解码**：提炼情绪词 + 光影关键词 + 时代/媒介关键词。
2. **L2 当前底片诊断**：读取 `ImageStats`（`lumaP50`、`highlightClipRatio`、`shadowClipRatio`、`meanSrgb`），决定是「先救底子」还是「直接塑风格」。
3. **L3 影调骨架设计**：决定落入哪一个影调象限（曝光、高光/阴影、黑白场、曲线形状）。
4. **L4 色彩功能布局**：明确主色调、聚焦色、辅助色，并锁定肤色/天空等视觉锚点。
5. **L5 参数落地与护栏校验**：写出精确的 LumaSway Control ID、数值、**调整理由** 与 **防翻车边界**。

下面给出 **6 种最具代表性的主观风格完整拆解**（均与 `knowledge/grading-styles.json` 知识库对齐）：

### 案例 1：日系空气感 / 通透清新（川内伦子 / 滨田英明方向）

- **主观感觉拆解**：「亮、轻盈、温柔、略微偏青蓝、暗部不死黑、颜色干净不刺眼」。
- **影调象限**：高调 + 软调（亮而不炸，暗部留空气）。
- **色彩角色**：主色调为浅青蓝与奶白；聚焦色为柔和肤色或淡黄/浅绿植物；辅助色全部降纯度。
- **参数逐步推导**：
  1. `light.exposure = +0.35` — 整体提亮进入高调区间，奠定轻盈呼吸感（若原图 `lumaP50 > 0.55` 则收窄到 `+0.10` 防过曝）。
  2. `light.highlights = -26` — 压住亮部云层与白衬衫细节，做到「亮但不刺眼」。
  3. `light.shadows = +38` — 大幅打开暗部，消除沉重黑影。
  4. `light.contrast = -14` — 降低全局反差，模拟日系低反差过曝软调。
  5. `color.temperature = -6`、`color.tint = +2` — 轻微偏冷清澈感，加一点点品红防止冷调带绿显脏。
  6. `color.vibrance = -8`、`color.saturation = -10` — 减饱和度是空气感的核心，去除数码艳丽味。
  7. `hsl.blue.hue = -12`、`hsl.blue.sat = -18`、`hsl.blue.lum = +18` — 把深蓝天推向更清澈的浅青蓝并提亮。
  8. `hsl.green.hue = +12`、`hsl.green.sat = -24`、`hsl.green.lum = +10` — 压住杂乱草绿，转为清爽淡青绿。
  9. `hsl.orange.lum = +10`、`hsl.orange.sat = -8` — 保证人物肤色白净通透不发黄。
  10. `grading.shadows.hue = 205`、`grading.shadows.sat = 14` — 暗部注入极轻的日系青蓝空气层。
  11. `effects.fade = 8`、`effects.grain = 10` — 轻抬黑位与细腻颗粒，模仿中画幅负片（如 Portra 400 +1 EV 过曝）的绵密感。
- **翻车警戒线**：切忌高光溢出（`highlightClipRatio > 0.05` 时停加 `exposure`）；切忌把 `clarity` 拉正（正清晰度会瞬间毁掉柔和空气感）。

### 案例 2：王家卫港风霓虹 / 复古青绿电影（杜可风 / 《重庆森林》《堕落天使》方向）

- **主观感觉拆解**：「湿热、霓虹、荧光灯偏绿暗部、暖红高光溢出感、略带颗粒与褪色」。
- **影调象限**：低调 + 软调（暗部厚重但泛青绿雾感，高光不刺眼）。
- **色彩角色**：主色调为荧光青绿暗部；聚焦色为暖琥珀/霓虹红黄招牌；辅助色（蓝/紫）降饱和防杂乱。
- **参数逐步推导**：
  1. `light.highlights = -32`、`light.shadows = +14` — 控住夜景灯箱不过曝，同时保留暗巷纹理。
  2. `light.contrast = +12`、`effects.fade = 16` — 中间调保持胶片张力，但用褪色把纯黑抬成灰绿底，模拟冲印暗部密度。
  3. `color.temperature = +8`、`color.tint = -12` — 关键一步：向绿轴偏移（`-12`）复刻 90 年代香港旧荧光灯管的绿色偏色。
  4. `grading.shadows.hue = 152`、`grading.shadows.sat = 32` — 阴影注入标志性的翡翠青绿。
  5. `grading.highlights.hue = 38`、`grading.highlights.sat = 22` — 高光给暖琥珀金，与青绿暗部形成湿热电影反差。
  6. `hsl.red.hue = +8`、`hsl.red.sat = +18`、`hsl.yellow.hue = -12` — 让霓虹灯牌和暖光更浓郁偏琥珀红。
  7. `hsl.green.hue = +18`、`hsl.green.sat = -14` — 绿轴向青蓝靠拢，避免塑料荧光绿。
  8. `curve.green = [[0,0.04],[0.5,0.52],[1,0.97]]` — 绿通道暗部微抬、高光微压，彻底锁死胶片青绿暗调特征。
  9. `effects.grain = 30`、`effects.vignette = -24` — 推冲 800–1600 度电影胶片的粗颗粒与暗角聚焦。
- **翻车警戒线**：如果画面有特写人脸，把 `color.tint` 从 `-12` 收回到 `-5` 并提 `hsl.orange.lum = +8`，避免脸部发绿。

### 案例 3：冰岛冷峻 / 城市黑金风光（Thomas 看看世界冷暖对比范式）

- **主观感觉拆解**：「深邃、冷酷高级、暗部干净利落、金色高光或灯光如刀锋般跳出」。
- **影调象限**：低调 + 硬调（大光比、深黑场、锐利微反差）。
- **色彩角色**：主色调为低饱和深青蓝/石墨黑；聚焦色为暖橙金灯光或日出峰顶；其他色相（绿/紫/品红）大幅消音。
- **参数逐步推导**：
  1. `light.exposure = -0.25`、`light.blacks = -22` — 压低环境光并踩实黑位，确立「黑金」或「极地冷峻」基调。
  2. `light.highlights = -28`、`light.whites = +14` — 保护光源核心不死白，同时让高光边缘保持金属锐度。
  3. `light.contrast = +22`、`light.dehaze = +20`、`light.clarity = +18` — 扫清城市/山谷雾气，拉开石块与玻璃立面的立体感。
  4. `color.temperature = -14` — 环境基调拉冷。
  5. `hsl.green.sat = -65`、`hsl.purple.sat = -60`、`hsl.magenta.sat = -60` — **核心减法**：清空所有干扰杂色，让画面瞬间变高级。
  6. `hsl.blue.hue = -12`、`hsl.blue.sat = -30`、`hsl.blue.lum = -28` — 压暗蓝天与暗建筑，得到沉稳深邃的钢青黑。
  7. `hsl.orange.hue = -6`、`hsl.orange.sat = +22`、`hsl.orange.lum = +10` — 点燃「聚焦色」：让路灯、车流与日落金光成为唯一视觉焦点。
  8. `grading.shadows.hue = 212`、`grading.shadows.sat = 22`、`grading.highlights.hue = 36`、`grading.highlights.sat = 18` — 强化明暗冷暖分离。
  9. `effects.vignette = -26` — 压暗四角，把视线死死锁进中心金光区域。
- **翻车警戒线**：若画面本来偏暗（`lumaP50 < 0.28`），跳过负 `exposure`，改为 `shadows +15` + `blacks -12` 保留暗部建筑结构。

### 案例 4：柯达 Portra 400 暖调胶片人像

- **主观感觉拆解**：「肤色温润健康、高光如奶油般顺滑过渡、暗部略暖微灰、绿色自然偏橄榄、耐看不数码」。
- **影调象限**：中偏高调 + 柔和过渡。
- **色彩角色**：主色调为暖米白与橄榄绿环境；聚焦色为温润橘粉肤色；蓝色天空柔和偏青不抢镜。
- **参数逐步推导**：
  1. `light.highlights = -28`、`light.shadows = +22` — 模拟负片宽容度，柔化高光肩部、保留暗部肤色过渡。
  2. `light.contrast = +6`、`light.clarity = -6` — 极轻的负清晰度柔化皮肤毛孔与刺眼数码锐边。
  3. `color.temperature = +10`、`color.tint = +4` — Portra 标志性的暖阳光与极微暖品红底色，让肤色红润不蜡黄。
  4. `hsl.orange.hue = -4`、`hsl.orange.sat = -6`、`hsl.orange.lum = +8` — 肤色微向红润靠拢、去油腻高饱和、提明度显干净。
  5. `hsl.green.hue = -18`、`hsl.green.sat = -24`、`hsl.green.lum = -8` — 把数码鲜绿草地压成温润的复古橄榄绿，衬托人物。
  6. `hsl.blue.hue = -10`、`hsl.blue.sat = -20` — 柔和胶片天空蓝。
  7. `grading.highlights.hue = 42`、`grading.highlights.sat = 14`、`grading.shadows.hue = 190`、`grading.shadows.sat = 8` — 暖高光配极淡中性偏青阴影，避免整张图「全黄一片」。
  8. `effects.fade = 10`、`effects.grain = 16` — 负片细腻银盐质感。
- **翻车警戒线**：切忌在暖光室内再次叠加 `temperature > +15`，否则白墙与皮肤会彻底发橙。

### 案例 5：好莱坞电影青橙（Teal & Orange）

- **主观感觉拆解**：「大片感、影院色彩分离、皮肤立体、夜景/阴天蓝绿背景与暖光强对比」。
- **影调象限**：中低调 + 电影 S 曲线反差。
- **参数逐步推导**：
  1. `curve.master = [[0,0.03],[0.25,0.20],[0.75,0.80],[1,0.96]]` — 经典电影 S 曲线：暗部微抬防死黑、中间调拉开反差、高光软滚降防断层。
  2. `light.highlights = -22`、`light.dehaze = +10` — 增加影院通透密度。
  3. `hsl.blue.hue = -24`、`hsl.aqua.hue = -10`、`hsl.blue.lum = -16` — 把普通蓝色统一推向电影青色（Teal）并压沉。
  4. `hsl.yellow.hue = -22`、`hsl.red.hue = +10` — 把红黄两端向中间暖橙收敛，全片色相只剩青橙两极。
  5. `hsl.green.sat = -35`、`hsl.purple.sat = -45` — 消音非互补杂色。
  6. `grading.shadows.hue = 198`、`grading.shadows.sat = 28`、`grading.highlights.hue = 34`、`grading.highlights.sat = 20`、`grading.balance = -10` — 阴影深青、高光暖橙，平衡略偏暗部。
- **翻车警戒线**：`grading.shadows.sat` 不超过 `35`，否则人脸阴影和白衬衫褶皱会变「阿凡达青」。

### 案例 6：森山大道式高反差黑白街拍

- **主观感觉拆解**：「粗粝、高反差、光影如刀切、街头张力、银盐颗粒」。
- **影调象限**：硬调强反差。
- **参数逐步推导**：
  1. `color.saturation = -100` — 抽离全部色度，让观者只读线条、光影与表情。
  2. `light.contrast = +38`、`light.blacks = -30`、`light.whites = +24` — 极化黑白场，压缩灰色中间带。
  3. `light.clarity = +28`、`light.texture = +18` — 强化柏油路面、砖墙、衣褶的微结构。
  4. `hsl.blue.lum = -32`、`hsl.red.lum = +12`、`hsl.orange.lum = +10` — 经典黑白「红滤镜」数学等价：压黑天空与水面、提亮肤色与砖红建筑。
  5. `effects.grain = 42`、`effects.vignette = -30` — Tri-X 400 推冲到 3200 度的粗颗粒与强烈聚焦暗角。

---

## 六、自然语言主观词 → LumaSway 参数语义词典（人类速查 / Agent 映射表）

| 用户常见口语表达 | 背后的物理/美学问题 | 首选 LumaSway 参数与方向 | 常见错误（切勿执行） |
| :--- | :--- | :--- | :--- |
| 「太灰了 / 不通透 / 像蒙了层雾」 | 动态范围偏窄 + 灰雾偏移 | `light.blacks -10~-22`, `light.whites +8~+18`, `light.dehaze +12~+26`, `light.clarity +8~+16` | 只拉高 `exposure`（更泛白）或猛拉 `saturation`（发脏） |
| 「太闷了 / 脸太黑 / 逆光看不清」 | `lumaP50` 或 `lumaP25` 偏低 | `light.shadows +22~+48`, `light.exposure +0.2~+0.5`, `hsl.orange.lum +8~+15` | 暴拉 `exposure +1.5` 导致背景天空彻底死白 |
| 「天空太亮 / 白成一片」 | `highlightClipRatio` 过高 | `light.highlights -35~-70`, `hsl.blue.lum -15~-35`, `light.dehaze +10~+18` | 只降整体 `exposure` 导致前景人物全黑 |
| 「颜色太杂 / 看起来很乱、显脏」 | 超过 3 种高饱和色相竞争 | 识别主色调后，在 HSL 中把无关色带 `sat -25~-65`，邻近色 `hue` 向主色靠拢 | 整体拉高 `vibrance`（越拉越杂） |
| 「想要胶片感 / 不要数码味」 | 数码对比生硬、黑位死黑、无银盐颗粒 | `effects.fade 8~18`, `effects.grain 14~28`, `light.highlights -20~-35`, `light.clarity -8~0`, 轻微冷暖 `grading` | 拉高 `detail.sharpness` + `clarity`（加重数码感） |
| 「想要高级感 / 莫兰迪 / 杂志风」 | 色彩纯度过高、主次不分 | `color.saturation -12~-24`, `light.contrast +8~+16`, HSL 精准压杂色留单一聚焦色 | 套用高饱和网红滤镜 |
| 「肤色发黄 / 发红 / 气色差」 | `orange` 饱和度过高或色偏 | 发黄：`hsl.orange.hue -5`, `hsl.orange.sat -10`, `hsl.orange.lum +8`；发红：`hsl.red.hue +6`, `hsl.red.sat -12` | 大幅调全局 `temperature` 导致背景彻底偏蓝 |
| 「更有立体感 / 电影层次」 | 缺少明暗反差与冷暖纵深 | `curve.master` 轻 S 曲线、`grading.shadows` 偏冷 + `grading.highlights` 偏暖、`effects.vignette -14~-24` | 仅拉 `contrast +60`（死黑死白且色彩过爆） |

---

## 七、Agent 专用确定性决策协议（供内置 BYOK 与外部 CLI/MCP Agent 严格执行）

无论你是 LumaSway 内置的 Agent Studio，还是通过 `lumasway` CLI / `lumasway mcp` 调用的外部 Agent，生成任意 `EditPlan` 时必须严格遵守以下 **5 步推理协议**：

### Step 1：先测量，再构思（Never Guess Without Stats）
- 必须读取 `ImageStats`（`lumaP05/p25/p50/p75/p95`, `shadowClipRatio`, `highlightClipRatio`, `meanSrgb`, `diagnoses`）。
- 若 `lumaP50 < 0.28`，优先安排曝光/阴影纠偏，不可在欠曝底片上叠加负曝光风格。
- 若 `highlightClipRatio > 0.04`，必须优先包含负向 `light.highlights`（`-25` 到 `-65`）。
- 若 `lumaP95 - lumaP05 < 0.48` 且用户未明确要求「低反差/雾感」，应轻度撑开黑白场或加去雾。

### Step 2：在 `intentUnderstanding` 中显式写出三层理解
1. **我看到当前照片的状态**（引用具体指标，如 `lumaP50`、高光溢出率、冷暖均值）。
2. **我如何理解用户的主观审美意图**（拆解为影调象限 + 主色调/聚焦色/辅助色）。
3. **本方案的取舍与保护项**（例如如何保护天空高光或人物肤色不被风格破坏）。

### Step 3：按 6 阶段顺序编排操作，每步给出因果型 `reason`
- 优先修正 **Primary Tone** (`exposure`, `highlights`, `shadows`, `whites`, `blacks`, `dehaze`, `contrast`)
- 其次 **Primary Color** (`temperature`, `tint`, `vibrance`, `saturation`)
- 再做 **Secondary HSL & Color Grading** (`hsl.*`, `grading.*`, `curve.*`)
- 最后 **Spatial & Finishing** (`clarity`, `texture`, `fade`, `vignette`, `grain`, `sharpness`, `denoise`)
- 每条操作的 `reason` 必须说明 **「为了什么视觉目标 + 防止什么副作用」**，禁止只写「调高对比度」。

### Step 4：强制安全护栏（Guardrails）
1. **单步克制**：若用户未要求夸张特效，单次 `light.exposure` 建议在 `[-0.8, +0.8]`、`color.saturation` 在 `[-35, +25]`、`grading.*.sat` 在 `[0, 35]`（黑白模式 `saturation = -100` 除外）。
2. **互斥冲突检查**：
   - 不要同时把 `light.blacks < -25` 和 `effects.fade > 15` 叠用（前者压黑、后者抬灰，互相抵消浪费动态范围）。
   - 人像/柔美日系场景避免 `light.clarity > +10`（会显皮肤粗糙斑驳）。
   - 降噪（`detail.denoise > 20`）与高锐化（`detail.sharpness > 40`）不要盲目同时拉满。
3. **非破坏与幂等**：所有输出必须经过 `recipe validate` / 本地内核渲染验证，绝不改动原片。

### Step 5：标准输出范例（JSON）

```json
{
  "intentUnderstanding": "当前照片中位亮度偏暗（lumaP50=0.29）且高光接近溢出（4.8%）。你希望呈现「干净通透的日系空气感」，我将拆解为「高调软反差影调 + 浅青蓝主色 + 压低杂绿 + 温和肤色保护」四层，先抢救高光并打开暗部，再做轻度减饱和与暗部淡青铺底。",
  "summary": "抢救高光并提亮暗部，建立清透柔和的日系空气感色调",
  "operations": [
    { "op": "set", "id": "light.exposure", "value": 0.30, "reason": "当前画面偏暗（p50=0.29），轻提 +0.30 EV 进入明亮呼吸感区间" },
    { "op": "set", "id": "light.highlights", "value": -38, "reason": "高光接近溢出（4.8%），压回天空与受光面细节避免惨白" },
    { "op": "set", "id": "light.shadows", "value": 36, "reason": "打开暗部层次，消除沉重阴影以符合日系轻盈影调" },
    { "op": "set", "id": "light.contrast", "value": -12, "reason": "降低全局硬反差，让亮暗过渡更柔和" },
    { "op": "set", "id": "color.temperature", "value": -6, "reason": "轻微拉冷奠定清澈空气感主色调" },
    { "op": "set", "id": "color.saturation", "value": -10, "reason": "克制全局纯度，去除数码艳丽感" },
    { "op": "set", "id": "hsl.blue.hue", "value": -12, "reason": "蓝天向浅青色微调，贴近日系负片清澈蓝色" },
    { "op": "set", "id": "hsl.blue.lum", "value": 16, "reason": "提亮蓝色明度，让天空轻盈通透而不压抑" },
    { "op": "set", "id": "hsl.green.sat", "value": -22, "reason": "压低草木杂绿饱和度，减少干扰色" },
    { "op": "set", "id": "hsl.orange.lum", "value": 8, "reason": "保护并轻提肤色明度，避免整体偏冷导致人物显暗" },
    { "op": "set", "id": "grading.shadows.hue", "value": 205, "reason": "暗部注入极轻的青蓝空气层" },
    { "op": "set", "id": "grading.shadows.sat", "value": 12, "reason": "保持克制染色强度（12），避免暗部泛青发脏" },
    { "op": "set", "id": "effects.fade", "value": 8, "reason": "轻抬纯黑底端，模拟日系胶片柔和暗部" }
  ]
}
```

---

## 八、参考文献与版权溯源声明

本指南的方法论由 LumaSway 团队基于光学与色彩科学第一性原理独立编写，并综合参考了以下摄影师、教育者、开源社区与行业经典著作的核心思想。所有参考来源均保留明确归属；如需深入学习原文或完整视频，请直接访问原作者主页支持原创：

1. **Thomas看看世界（储卫民 / Thomas Chu）**，《后期调色全靠感觉？浅谈主色调、聚焦色和辅助色理论在摄影后期中的应用》，图虫：<https://thomaskksj.tuchong.com/t/46608705/>（主色调 / 聚焦色 / 辅助色功能理论、冷暖对比与「先影调后色彩」核心思路）
2. **JustYøu**，《【值得收藏】全网终于有人把后期调色说清楚了！摄影调色没思路？这个视频帮你建立完整的调色体系》，YouTube：<https://www.youtube.com/watch?v=CrOHvPpduag>（影调定骨架 / 色彩定基调 / 风格塑灵魂三层体系、肤色保护与告别盲目套预设的方法论）
3. **Great Big Photography World**, *Photo Editing Workflow Tutorial: 101 Guide*: <https://greatbigphotographyworld.com/blog/photo-editing-workflow-tutorial>（从构图裁切、白平衡、曝光、反差、色彩、局部锐化/降噪到输出的系统化工作流顺序）
4. **Alexis Van Hurkman**, *Color Correction Handbook: Professional Techniques for Video and Cinema* (Peachpit Press)（一级影调先于一级校色、一级与二级调色分离、示波器/直方图优先的影视调色标准范式）
5. **Ansel Adams**, *The Negative* (Little, Brown and Company)（Zone 0–X 分区曝光体系与明度锚点理论）
6. **darktable Project**, *Scene-Referred Workflow & Color Balance RGB Documentation*: <https://docs.darktable.org/>（线性光域与显示域分离处理的开源影像管线实践）
7. **LumaSway 16 套摄影风格与调色知识库**：每套预设的独立参考来源（摄影师、影片、胶片数据手册、YouTube/Bilibili 教学链接）完整记录于 [knowledge/grading-styles.json](../../knowledge/grading-styles.json)。
