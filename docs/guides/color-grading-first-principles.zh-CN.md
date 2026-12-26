# 弄影调色第一性原理指南：从光学感知、主观风格到精确参数的完整拆解

[候选复测与定向微调](proposal-review.zh-CN.md) · 在 Mac 和 iPhone 标记保护点，比较强度与前后读数，按需起草一次微调。

[English](color-grading-first-principles.md) · [调色案例练习](grading-examples.zh-CN.md) · [返回中文主页](../../README.zh-CN.md) · [调色知识库 JSON](../../knowledge/grading-styles.json) · [Agent 技能说明](../../skills/lumasway/SKILL.md)

> **文档定位（双受众核心文档）**
> 1. **给人类摄影爱好者与专业玩家学习**：不背「神秘参数表」，从光线物理、人眼感知与美术配色出发，理解每一个滑块为什么存在、何时该动、何时绝不能动。
> 2. **给内置 AI 与外部 Agent 决策**：提供可验证的统计阈值、固定推理顺序、参数护栏与「主观风格词到精确 LumaSway 参数」的确定性拆解协议，避免 Agent 盲目堆砌滑块或套用不匹配当前照片直方图的预设。

---

## 一、第一性原理：为什么这样调有效，那样调会「翻车」

判断一个调整是否有效，先区分场景光、显示编码和观看感受。它们分别回答光有多少、像素怎样存储、画面看起来怎样。

### 1.1 从线性光到显示编码

- **场景与传感器**：在线性响应区内，减去黑电平的传感器信号近似随入射光量成比例。`light.exposure` 在工作域乘以 `2^EV`，所以 `+1 EV` 让线性信号翻倍。传感器饱和处只能保留已有信息。
- **显示编码与观看**：线性 RGB 灰值 `0.18` 经标准 sRGB 编码约为 `0.461`。显示函数、观看环境与人眼的亮度感受分别影响结果。 [W3C sRGB 定义](https://www.w3.org/TR/css-color-4/#predefined-sRGB)
- **照明与物体**。把不透明的漫反射表面近似为 `入射光谱 × 表面反射率`，就能解释同一块灰布为什么在暖光和冷阴影里有两种颜色。用同一材质的受光面与阴影做两次取样。若两处由不同光源照亮，一组全局白平衡只会给它们施加同一变换。把这部分差异保留下来，往往比统一色温更接近现场。 [课程第 3 项，05:35](https://www.bilibili.com/cheese/play/ep72454)
- **对 LumaSway 引擎与调色的直接推论**：
  - **曝光、白平衡、基础影调和空间细节**使用 Linear Rec.2020。RAW 白平衡用 `wb.kelvin` / `wb.tint`，栅格用 `color.warmth` / `color.tint`。下文冷暖百分比示例使用栅格控件。
  - **HSL、三段色彩分级、曲线、3D LUT 与收尾效果**作用于编码后的 sRGB 或 Display P3。等宽的 HSL 角度便于分组，视觉差异随色相、亮度和色度变化。

### 1.2 明度优先于色度（Luminance First, Chroma Second）

- 人类视网膜中负责空间细节与明暗对比的通路分辨率远高于色彩通路（这也是视频编码敢用 4:2:0 压缩色度而不压缩亮度的生理原因）。
- **核心推论**：**影调（黑白灰关系）是照片的骨架，色彩只是附着在骨架上的皮肤。**
  - 一张曝光发闷、黑白场未锚定的照片，无论怎样拉高饱和度或套 LUT，观感都会「发脏、廉价」。
  - 同一张照片，只要把黑位踩实、中间调反差拉开、高光留出呼吸感，哪怕几乎不加饱和度，也会立刻显得「通透、立体」。
  - 这一原则在风光摄影师 Thomas看看世界（储卫民）的后期体系、视觉艺术家 JustYøu 的「影调定骨架、色彩定基调、风格塑灵魂」方法论，以及影视调色经典教材 *Color Correction Handbook*（Alexis Van Hurkman）的「Primary Contrast 先于 Primary Color Balance」中高度一致。

### 1.3 视觉引力与色彩拮抗（人眼看什么、怕什么）

1. **视觉引力三要素**：观众的眼睛会不受控制地优先看向画面中 **最亮、反差最高、饱和度最突出** 的区域。因此，调色不仅是「好看」，更是用明度与饱和度的「加减法」把视线引导到主体上，把无关背景压暗、降饱和、统色相。
2. **色彩拮抗轴（Opponent Process）**：人眼神经通过两对拮抗通道感知白平衡：
   - **蓝—黄轴（`color.warmth` 色温）**：偏向自然光照变化（晴空阴影偏蓝、夕阳烛光偏黄），人眼对这一轴的审美宽容度较高，常用来定整体冷暖情绪。
   - **绿—品红轴（`color.tint` 色调）**：常见于荧光灯/LED 偏色或劣质镀膜；人眼对肤色发绿极其敏感。除非刻意营造港风荧光灯/赛博氛围，否则 `color.tint` 应保持克制（通常 `±12` 以内）。

---

## 二、把「感觉」翻译成数字：直方图、分区曝光与影调象限

`inspect --include-stats` 用输入图计算显示编码后的 luma。下面借用安塞尔·亚当斯分区的语言给统计量建立直觉。表格区间用作弄影的观察参考，原分区体系描述的是曝光和印相控制。中位数也不能定位直方图峰值，黑白阈值只统计接近端点的画面面积。

### 2.1 亚当斯分区（Zone 0–X）与 LumaSway 统计字段映射

| 分区（Zone） | 视觉含义 | sRGB 亮度区间 | LumaSway 观测指标 | 调色策略与对应参数 |
| :--- | :--- | :--- | :--- | :--- |
| **Zone 0–I** | 死黑，无纹理 | `0.00 – 0.05` | `shadowClipRatio`（`<0.02` 像素占比）、`lumaP05` | 电影硬调允许 `1%–3%` 极暗锚点；人像/空气感需防死黑，用 `light.blacks` / `effects.fade` 抬起 |
| **Zone II–III** | 深暗部，保留质感纹理（暗岩石、黑发、树影） | `0.05 – 0.25` | `lumaP05` 至 `lumaP25` | 用 `light.shadows` 打开层次；用 `grading.shadows` 注入情绪冷暖 |
| **Zone IV–VI** | 中间调骨架（中灰 `18%`、绝大多数肤色、建筑立面） | `0.25 – 0.70` | `lumaP50`（健康曝光基准 `0.38–0.56`） | 主体亮度由 `light.exposure` 定基准，立体感由 `light.contrast` / `detail.clarity` / `curve.master` 塑造 |
| **Zone VII–VIII** | 有纹理的高光（云层、白雪、婚纱、受光面皮肤） | `0.70 – 0.94` | `lumaP75` 至 `lumaP95` | 通透感与层次的关键带；过曝前用 `light.highlights` 负向拉回，用 `light.whites` 控制通透上限 |
| **Zone IX–X** | 刺眼高光、光源本体、死白溢出 | `0.94 – 1.00` | `highlightClipRatio`（`>0.97` 像素占比） | 除太阳/路灯芯外，重要区域不可进入此区；`highlightClipRatio > 0.04` 触发高光抢救 |

### 2.2 影调四象限：用两个维度定义任意情绪

高、中、低调描述大面积像素处在明暗轴的哪一段。长、中、短调描述画面覆盖的范围。局部硬软取决于边缘、过渡和光比。亮背景和一小片深色头发可以同属高长调，整体跨度大时也可能仍有柔和过渡。读 `lumaP50` 和 `lumaSpan` 后，再看直方图形状和实际区域。 [课程第 11 项，08:21 与 26:58](https://www.bilibili.com/cheese/play/ep72460)

任何主观风格词，第一步都可以落在 **明暗基准（高调 / 中调 / 低调）** 与 **反差跨度（硬调 / 软调）** 构成的平面上：

| 影调象限 | 直方图特征 | 典型心理情绪 | LumaSway 参数骨架 |
| :--- | :--- | :--- | :--- |
| **高调 + 软调**（亮且柔和） | 中位数偏亮（例 `p50 ≈ 0.55–0.68`），黑位抬起 | 日系空气感、清透、治愈、温柔 | `exposure +0.25~+0.60`, `highlights -15~-35`, `shadows +25~+45`, `contrast -10~-20`, `fade 5~14` |
| **高调 + 硬调**（亮且锐利） | 峰偏右但黑场扎实，中高反差 | 商业时尚、明快夏日光影、极简建筑 | `exposure +0.20~+0.40`, `whites +15~+30`, `blacks -10~-20`, `contrast +15~+25`, `clarity +10~+20` |
| **低调 + 硬调**（暗且戏剧） | 中位数偏暗（例 `p50 ≈ 0.22–0.36`），高光局部跳跃 | 城市黑金、冰岛冷峻、赛博夜景、硬核黑白 | `exposure -0.15~-0.45`, `blacks -15~-35`, `contrast +18~+35`, `dehaze +15~+30`, `vignette -18~-32` |
| **低调 + 软调**（暗且克制） | 峰偏左，暗部被雾化抬灰，高光温和压低 | 王家卫胶片情绪、油画暗调、北欧阴郁、复古人像 | `exposure -0.10~-0.30`, `highlights -25~-45`, `contrast -5~+10`, `fade 10~22`, `clarity -8~+5` |

### 2.3 「通透感」的第一性原理拆解

很多用户说「照片发灰、不够通透」，新手常误以为「拉高曝光 + 拉高饱和度 = 通透」，结果画面泛白刺眼。真正的通透感由 **四个可量化的物理条件** 决定：

1. **动态范围撑开（干净的黑白场）**：`lumaP95 - lumaP05` 过窄（`< 0.45`）必显发灰；应轻压 `light.blacks`（`-8` 到 `-22`）并轻提 `light.whites`（`+8` 到 `+22`），而非单纯拉曝光。
2. **剔除大气灰雾**：逆光、雾霾或镜头眩光在暗部叠加了一层均匀白纱；使用 `light.dehaze`（`+10` 到 `+28`）扣除物理灰雾偏移。
3. **中频反差与边界清晰**：适度提升 `detail.clarity`（`+8` 到 `+20`，风景/建筑）或 `detail.texture`（`+6` 到 `+15`，保留细纹不生光晕）。
4. **色彩洁净（减法优于加法）**：画面同时存在 5–6 种高饱和杂色时，大脑会感觉「浑浊、不透气」；通过 HSL 压低非主色饱和度，画面反而立刻通透。

---

## 三、色彩功能学与配色原理：告别凭感觉乱拉色块

用主色调定环境，用聚焦色承接视线，用辅助色保留过渡和可信的物体颜色。面积、位置与周边反差共同决定一个色块的作用，灰白也可以主导画面。 [储卫民的色彩角色文章](https://thomaskksj.tuchong.com/t/46608705/)

### 3.1 三大色彩功能角色（Dominant / Focal / Subordinate）

1. **主色调（Dominant Color）**
   - **作用**：决定整张照片的环境温度与情绪底色（冷峻的青蓝、温暖的琥珀、复古的暗绿）。
   - **LumaSway 实现路径**：先用 `color.warmth` / `color.tint` 定整体偏向，再用 `grading.shadows` / `grading.midtones` 统一大面积环境光，最后在 HSL 中把邻近杂色的 **色相（Hue）向主色调靠拢**。
2. **聚焦色 / 点缀色（Focal / Accent Color）**
   - **作用**：打破主色调单调感，充当视觉中心（例如冰蓝雪山里的红帐篷、青绿夜景里的暖黄路灯与皮肤、冷灰街道上的橙色出租车）。
   - **LumaSway 实现路径**：在 HSL 面板中，**保持或轻提聚焦色的 `sat` 与 `lum`**，同时将与之竞争的无关色带降饱和。
3. **辅助色（Subordinate Color）**
   - **作用**：做过渡缓冲，并保留人类对真实世界的信任锚点（例如自然树叶的绿、真实肤色的橙黄、天空的蓝）。
   - **LumaSway 实现路径**：轻度降饱和（`-10` 到 `-35`）避免抢戏，但绝不随意把辅助色扭曲成违背常识的怪色。

### 3.2 四种可落地的经典配色结构

| 配色模型 | 色轮关系 | 典型视觉效果 | LumaSway 核心控色手法 |
| :--- | :--- | :--- | :--- |
| **互补色冷暖对比** | 约 `180°`（如青蓝 `205°` vs. 暖橙 `32°`） | 立体感与戏剧张力最强（好莱坞电影、城市黑金、雪山日落） | `grading.shadows.hue = 200~215`, `grading.highlights.hue = 30~45`; HSL 收敛蓝青与橙黄，压低紫/品红/杂绿 |
| **邻近色统一** | 约 `30°–60°`（如黄绿 + 森林绿 + 青绿，或红 + 橙 + 金） | 柔和、沉浸、油画感、森系/秋日叙事 | 在 HSL 中把相邻色带的 `hue` 朝中心色偏移（如 `hsl.yellow.hue -20`, `hsl.green.hue +20`），压制对立色 |
| **单色 + 单点缀** | 整体低饱和冷灰/暖棕 + 1 个高辨识度色相 | 极简、杂志感、都市孤独感（莫兰迪 / 黑金） | 整体 `color.saturation -15~-30` 或 HSL 压低 6–7 个色带，只留 `orange` 或 `red` 保持正饱和 |
| **纯黑白单色** | 用明度区分形状和层次 | 纪实、建筑几何、情绪肖像 | `color.saturation = -100`，按需重置后续会着色的分级、RGB 通道曲线与 LUT，用主曲线塑造灰阶 |

### 3.3 不可逾越的红线：肤色保护与颜色洁净

- **肤色色相带**：自然光下可从红、橙及相邻色带开始检查。白平衡、彩色照明和先前编辑都会移动样本，HSL 也会改到同色的衣物与背景。用人物与环境的实际画面确认调整范围。
- **操作铁律**：
  - 给画面做冷调（降低 `color.warmth` 或给暗部加青 `grading.shadows.hue ≈ 200°`）时，如果画面含有人像，**必须检查 `hsl.orange`**：通常微提 `hsl.orange.lum`（`+5` 到 `+15`）令肤色通透，同时避免 `hsl.orange.sat` 超过 `+15`（防蜡黄/猪肝色）或跌破 `-20`（防死灰）。
  - 想让天空更深邃、更具质感时，**优先降低 `hsl.blue.lum`（`-15` 到 `-35`）与 `hsl.aqua.lum`**，而不是暴拉 `hsl.blue.sat`——暴拉蓝色饱和度会产生廉价的「阿凡达蓝」和色彩断层。

### 3.4 弄影 8 色 HSL 色相正负方向速查（对应引擎精确数学）

`crates/lumasway-color/src/spaces.rs` 中 8 色中心角为红 `0°`、橙 `30°`、黄 `60°`、绿 `120°`、青 `180°`、蓝 `225°`、紫 `280°`、品红 `325°`，`hue` 滑块在 `[-100, +100]` 对应最高 `±35°` 平滑偏移：

| 色带 Control ID | 中心角 | 负值方向（`< 0`） | 正值方向（`> 0`） | 典型风格应用 |
| :--- | :--- | :--- | :--- | :--- |
| `hsl.red.hue` | `0°` | 偏洋红 / 玫红 | 偏橘红 / 铁锈红 | 港风霓虹、富士 NC 铁锈红用正值 |
| `hsl.orange.hue` | `30°` | 偏红润 / 桃粉 | 偏金黄 / 琥珀 | 肤色去蜡黄用轻微负值（`-4` 到 `-8`） |
| `hsl.yellow.hue` | `60°` | 偏暖橙 / 琥珀 | 偏柠檬黄绿 | 电影青橙、秋叶、Kodak Gold 暖黄用负值 |
| `hsl.green.hue` | `120°` | 偏暖橄榄 / 黄绿 | 偏冷翠 / 墨绿 / 青绿 | Portra 暖橄榄绿用负值（`-14`）；北欧冷森/富士 NC 青绿用正值（`+18..+26`） |
| `hsl.aqua.hue` | `180°` | 偏青绿 | 偏天蓝 | 青橙海水/雨街压青用负值 |
| `hsl.blue.hue` | `225°` | 偏青蓝 / 电影青（Teal） | 偏钴蓝 / 紫蓝 | 日系空气天、电影青橙、富士 CC 均用负值（`-12..-28`） |
| `hsl.purple.hue` | `280°` | 偏蓝紫 | 偏品红紫 | 夜景霓虹分离 |
| `hsl.magenta.hue` | `325°` | 偏紫红 | 偏朱红 | 花卉/晚霞偏红收拢 |

---

## 四、标准 6 步后期工作流与 LumaSway 精确渲染管线

综合 Great Big Photography World 的 12 步实操流程、Alexis Van Hurkman 的一级/二级调色顺序、JustYøu 的三层体系，以及 LumaSway Rust 内核（`crates/lumasway-imaging`）的 **真实数学执行顺序**，无论人类还是 Agent 都应按以下 6 步推进，而不是来回打架：

```text
[用户操作思维顺序]                         [LumaSway 引擎实际像素管线]
1. 构图校正 (Geometry)          ──────►   Stage D: 旋转 / 翻转 / 拉直 / 裁切 / 缩放
2. 影调骨架 (Primary Tone)      ──────►   Stage A (Linear Rec.2020): 白平衡 × 曝光 -> 影调 -> 全局饱和度
3. 白平衡与基础纯度 (Primary WB) ──────►   Stage A 同上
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
  5. `color.warmth = -6`、`color.tint = +2` — 轻微偏冷清澈感，加一点点品红防止冷调带绿显脏。
  6. `color.vibrance = -8`、`color.saturation = -10` — 减饱和度是空气感的核心，去除数码艳丽味。
  7. `hsl.blue.hue = -12`、`hsl.blue.sat = -18`、`hsl.blue.lum = +18` — 把深蓝天推向更清澈的浅青蓝并提亮。
  8. `hsl.green.hue = +12`、`hsl.green.sat = -24`、`hsl.green.lum = +10` — 压住杂乱草绿，转为清爽淡青绿。
  9. `hsl.orange.lum = +10`、`hsl.orange.sat = -8` — 保证人物肤色白净通透不发黄。
  10. `grading.shadows.hue = 205`、`grading.shadows.sat = 14` — 暗部注入极轻的日系青蓝空气层。
  11. `effects.fade = 8`、`effects.grain = 10` — 轻抬黑位与细腻颗粒，模仿中画幅负片（如 Portra 400 +1 EV 过曝）的绵密感。
- **翻车警戒线**：切忌高光溢出（`highlightClipRatio > 0.05` 时停加 `light.exposure`）；切忌把 `detail.clarity` 拉正（正清晰度会瞬间毁掉柔和空气感）。

### 案例 2：王家卫港风霓虹 / 复古青绿电影（杜可风 / 《重庆森林》《堕落天使》方向）

- **主观感觉拆解**：「湿热、霓虹、荧光灯偏绿暗部、暖红高光溢出感、略带颗粒与褪色」。
- **影调象限**：低调 + 软调（暗部厚重但泛青绿雾感，高光不刺眼）。
- **色彩角色**：主色调为荧光青绿暗部；聚焦色为暖琥珀/霓虹红黄招牌；辅助色（蓝/紫）降饱和防杂乱。
- **参数逐步推导**：
  1. `light.highlights = -32`、`light.shadows = +14` — 控住夜景灯箱不过曝，同时保留暗巷纹理。
  2. `light.contrast = +12`、`effects.fade = 16` — 中间调保持胶片张力，但用褪色把纯黑抬成灰绿底，模拟冲印暗部密度。
  3. `color.warmth = +8`、`color.tint = -12` — 关键一步：向绿轴偏移（`-12`）复刻 90 年代香港旧荧光灯管的绿色偏色。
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
  3. `light.contrast = +22`、`light.dehaze = +20`、`detail.clarity = +18` — 扫清城市/山谷雾气，拉开石块与玻璃立面的立体感。
  4. `color.warmth = -14` — 环境基调拉冷。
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
  2. `light.contrast = +6`、`detail.clarity = -6` — 极轻的负清晰度柔化皮肤毛孔与刺眼数码锐边。
  3. `color.warmth = +10`、`color.tint = +4` — Portra 标志性的暖阳光与极微暖品红底色，让肤色红润不蜡黄。
  4. `hsl.orange.hue = -4`、`hsl.orange.sat = -6`、`hsl.orange.lum = +8` — 肤色微向红润靠拢、去油腻高饱和、提明度显干净。
  5. `hsl.green.hue = -18`、`hsl.green.sat = -24`、`hsl.green.lum = -8` — 把数码鲜绿草地压成温润的复古橄榄绿，衬托人物。
  6. `hsl.blue.hue = -10`、`hsl.blue.sat = -20` — 柔和胶片天空蓝。
  7. `grading.highlights.hue = 42`、`grading.highlights.sat = 14`、`grading.shadows.hue = 190`、`grading.shadows.sat = 8` — 暖高光配极淡中性偏青阴影，避免整张图「全黄一片」。
  8. `effects.fade = 10`、`effects.grain = 16` — 负片细腻银盐质感。
- **翻车警戒线**：切忌在暖光室内再次叠加 `color.warmth > +15`（或过高 `wb.kelvin`），否则白墙与皮肤会彻底发橙。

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
  3. `detail.clarity = +28`、`detail.texture = +18` — 强化柏油路面、砖墙、衣褶的微结构。
  4. 检查后续 `grading.*`、RGB 通道曲线和 `look.lut` 是否重新着色，并按需重置。HSL 接收的是已经去饱和的图像，按原色控制灰度需要独立的黑白通道混合能力。
  5. `effects.grain = 42`、`effects.vignette = -30` — Tri-X 400 推冲到 3200 度的粗颗粒与强烈聚焦暗角。

---

## 六、自然语言主观词 → LumaSway 参数语义词典（人类速查 / Agent 映射表）

| 用户常见口语表达 | 背后的物理/美学问题 | 首选 LumaSway 参数与方向 | 常见错误（切勿执行） |
| :--- | :--- | :--- | :--- |
| 「太灰了 / 不通透 / 像蒙了层雾」 | 动态范围偏窄 + 灰雾偏移 | `light.blacks -10~-22`, `light.whites +8~+18`, `light.dehaze +12~+26`, `detail.clarity +8~+16` | 只拉高 `exposure`（更泛白）或猛拉 `saturation`（发脏） |
| 「太闷了 / 脸太黑 / 逆光看不清」 | `lumaP50` 或 `lumaP25` 偏低 | `light.shadows +22~+48`, `light.exposure +0.2~+0.5`, `hsl.orange.lum +8~+15` | 暴拉 `exposure +1.5` 导致背景天空彻底死白 |
| 「天空太亮 / 白成一片」 | `highlightClipRatio` 过高 | `light.highlights -35~-70`, `hsl.blue.lum -15~-35`, `light.dehaze +10~+18` | 只降整体 `exposure` 导致前景人物全黑 |
| 「颜色太杂 / 看起来很乱、显脏」 | 超过 3 种高饱和色相竞争 | 识别主色调后，在 HSL 中把无关色带 `sat -25~-65`，邻近色 `hue` 向主色靠拢 | 整体拉高 `vibrance`（越拉越杂） |
| 「想要胶片感 / 不要数码味」 | 数码对比生硬、黑位死黑、无银盐颗粒 | `effects.fade 8~18`, `effects.grain 14~28`, `light.highlights -20~-35`, `detail.clarity -8~0`, 轻微冷暖 `grading` | 拉高 `detail.sharpness` + `clarity`（加重数码感） |
| 「想要高级感 / 莫兰迪 / 杂志风」 | 色彩纯度过高、主次不分 | `color.saturation -12~-24`, `light.contrast +8~+16`, HSL 精准压杂色留单一聚焦色 | 套用高饱和网红滤镜 |
| 「肤色发黄 / 发红 / 气色差」 | `orange` 饱和度过高或色偏 | 发黄：`hsl.orange.hue -5`, `hsl.orange.sat -10`, `hsl.orange.lum +8`；发红：`hsl.red.hue +6`, `hsl.red.sat -12` | 大幅调全局 `color.warmth` / `wb.kelvin` 导致背景彻底偏蓝 |
| 「更有立体感 / 电影层次」 | 缺少明暗反差与冷暖纵深 | `curve.master` 轻 S 曲线、`grading.shadows` 偏冷 + `grading.highlights` 偏暖、`effects.vignette -14~-24` | 仅拉 `contrast +60`（死黑死白且色彩过爆） |

---

## 七、Agent 专用确定性决策协议（供内置 BYOK 与外部 CLI/MCP Agent 严格执行）

无论你是 LumaSway 内置的 Agent Studio，还是通过 `lumasway` CLI / `lumasway mcp` 调用的外部 Agent，生成任意 `EditPlan` 时必须严格遵守以下 **5 步推理协议**：

### Step 1：先测量，再构思（Never Guess Without Stats）
- 读 `ImageStats`（亮度分位数、近黑近白比例、平均 RGB 和诊断提示）。低中位数、窄跨度或大面积近白都需要结合题材判读。保留有意的剪影、雾感和灯光。
- 有参考图时，使用 [本地对照](#reference-grading) 测量当前成片和候选方案，先确定想转移的关系。只有统计量时，把画面角色和局部细节写成待验证的假设。

### Step 2：在 `intentUnderstanding` 中显式写出三层理解
1. **我看到当前照片的状态**（引用具体指标，如 `lumaP50`、高光溢出率、冷暖均值）。
2. **我如何理解用户的主观审美意图**（拆解为影调象限 + 主色调/聚焦色/辅助色）。
3. **本方案的取舍与保护项**（例如如何保护天空高光或人物肤色不被风格破坏）。

### Step 3：按作用范围选控件，说明 `reason`
- 先定构图、影调和白平衡基准。依目标选择按明暗分级、按现有色相编辑或用曲线调整映射，再检查细节与收尾。像素执行顺序由内核固定。
- 给每条操作写一个视觉目标和可核对的风险，例如「压低蓝色色带饱和度，检查天空与蓝外套的变化」。

### Step 4：强制安全护栏（Guardrails）
1. **单步克制**：若用户未要求夸张特效，单次 `light.exposure` 建议在 `[-0.8, +0.8]`、`color.saturation` 在 `[-35, +25]`、`grading.*.sat` 在 `[0, 35]`（黑白模式 `saturation = -100` 除外）。
2. **互斥冲突检查**：
   - 不要同时把 `light.blacks < -25` 和 `effects.fade > 15` 叠用（前者压黑、后者抬灰，互相抵消浪费动态范围）。
   - 人像/柔美日系场景避免 `detail.clarity > +10`（会显皮肤粗糙斑驳）。
   - 降噪（`detail.denoise > 20`）与高锐化（`detail.sharpness > 40`）不要盲目同时拉满。
3. **非破坏、自动归一化与幂等**。在线 BYOK 与离线方案共用 `lumasway-ai` 的第一性原理护栏。校验前，`color.temperature` 按来源映射为 `color.warmth` 或 `wb.kelvin`，`colorSaturation` 归一为 `color.saturation`。归一后的饱和度为 `-100` 时，会移除黑白流程中无效的 HSL 项并重置下游着色。内核还会按目录裁剪参数、缓和黑位与褪色的冲突，并限制人像清晰度。随后由 `recipe validate` 和本地内核验证，保留原片。
4. **三段色相遥测**：当调用方提供 `GradingScope`（`shadows`/`midtones`/`highlights` 占比与 12 桶色相分布）时，Agent 应结合各影调段现有色相判断主色与溢出风险，而非仅凭全图均值猜测。
5. **尊重曝光要求**。压高光并保持整张照片亮度时，保留当前整体曝光。轻微提亮且未指定幅度时，在已有配方上最多增加 0.40 EV。高光溢出比例超过 4% 时，上限为 0.25 EV。Agent 方案会在应用前说明曝光修正。
6. **保留暗部纹理**。如果用户要求提亮整体并保留暗部细节，且方案压低了阴影，内核会把阴影改为在当前值上小幅增加，最多增加 12 点。保留剪影或明确要求压暗部时，优先沿用该要求。修正会显示在方案解释中。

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
    { "op": "set", "id": "color.warmth", "value": -6, "reason": "轻微拉冷奠定清澈空气感主色调" },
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

<a id="reference-grading"></a>

## 八、参考图仿色练习

这条学习路线根据储卫民《给摄影爱好者的色彩课》的 45 节付费正课、公开先导片和弄影代码编写。逐节核验采用官方中文字幕，并在影调仿色和色彩仿色两课复核了实际演示画面。每节的要点与时间定位参见核验表。 [逐节核验表](thomas-color-course-audit.md) · [作者的配色文章](https://chuweimin.com/tutorials/a/color-schemes-guide/) · [作者的风格分析文章](https://chuweimin.com/tutorials/a/analyze-photographer-style/)

| 课程主题 | 在弄影里练什么 |
| :--- | :--- |
| 1–9 · 色彩概论 | 辨认光源、物体反射和后期分别留下的线索。用同一张图练习曝光、白平衡与显示编码，核对导出色域。 |
| 10–19 · 色彩搭配 | 从黑白灰结构读到冷暖，再按色相、明暗和色度拆解主色、聚焦色与辅助色。作者公开文章使用 RYB 美术色环，弄影的数值角度来自 RGB/HSL。 |
| 20–33 · 工具与调色技术 | 给每个调整选作用范围。白平衡改整体，曲线改输入到输出的映射，HSL 按现有颜色选取，三段分级按明暗着色。三原色校准、可选颜色和区域蒙版各有独立的工作方式，需要按具体实现对应。最后用同一参考图分别做影调、色彩和质感三次练习。 |
| 34–46 · 风格实战 | 用夜景、阴雨、人像三张图验证同一个青橙关系。再对照青绿和两种光线下的卡通色，观察哪些效果来自现场光。用灰金、冷暖对比和诗意低饱和练习色彩减法，最后从案例逆推拍摄条件、保护色与出片取舍。 |

### 8.1 建立可比较的输入

选一张接近自己的题材、光向和光比的参考。写一句意图，例如「保留阴雨天的亮灰空气，让橙色雨衣在冷环境里突出」。写下两个保护对象，例如脸和灰色路面。先确定裁切和白平衡。弄影按嵌入的 RGB 或灰度 ICC 解码栅格图，未带配置文件的栅格图按 sRGB 解释，两张图都在 sRGB 成片上测量。嵌入配置文件损坏或不受支持时会返回解码错误。

### 8.2 先比影调，再决定转移哪些关系

用 `lumaP50` 看画面亮度的中间位置，用 `lumaSpan`（`lumaP95 - lumaP05`）看两端拉开多少。若两张照片的中位数接近，参考的跨度却更窄，先判断差异来自暗部抬起还是亮部压低，再选 `light.blacks`、`light.highlights` 或主曲线的小幅调整。曲线的横轴是输入，纵轴是输出。区间越陡，输入差异在输出中越明显。把高端曲线渐渐放平可以压缩高光间距，用白衣、云或灯罩确认纹理能否辨认。`nearWhiteRatio` 反映接近白色的面积，传感器或单通道剪切仍需单独判断。

### 8.3 用作用范围决定工具

先给色彩分配任务，再找落点。整体的白墙和灰路都偏绿时，先查光源和绿品红白平衡。中性面正常，只有阴影要偏青时，试 `grading.shadows`。只有蓝色路牌抢镜时，可试 `hsl.blue.sat`，同时检查蓝外套和天空有没有一起被压灰。主体和背景共享同一种颜色时，局部明暗或空间蒙版才有位置选择性。旧胶片参考也分三次看，先查黑白两端的过渡，再看颜色随明暗怎样变，最后在输出尺寸检查颗粒。

三原色校准改的是通道基础，可选颜色按颜色类别调节补色分量，通道混合把多路输入组合成一个输出通道。弄影的 `curve.red` / `curve.green` / `curve.blue` 各自对当前通道做一维映射，`curve.master` 则把同一条曲线应用到三个通道，因此也需要检查彩色区域。`grading.balance` 调整暗部与高光的分界，过渡由内核权重决定。课程里调整 ACR 混合范围、交叠区域和着色图层时，可把这些操作作为选区思路来理解。弄影此处提供取样和复核。 [课程第 21–30 项](thomas-color-course-audit.md#tools-and-techniques)

### 8.4 用本地报告做一次前后对照

手头没有原片或参考图时，可以用随仓库附带的色卡练习。曝光、分级、旋转前后取样和提交导出都有实测结果。 [色卡练习](grading-examples.zh-CN.md#color-chart-labs)

```sh
lumasway project create --input photo.jpg --project study.photoproj --json
lumasway compare --project study.photoproj --reference reference.jpg --json
lumasway ai plan --profile mock --project study.photoproj --prompt '保住亮部，让环境稍冷' --out draft.json --json
lumasway compare --project study.photoproj --reference reference.jpg --plan draft.json --strength 0.5 --json
lumasway preview --project study.photoproj --plan draft.json --strength 0.5 --out draft.png --json
```

以上示例中 `mock` 提供离线起稿，参考关系由你看图和读报告确定。也可以把自己编写的 `EditPlan` 传给 `--plan`。外部 Agent 可调用 MCP 的 `compare_grading`，把 `plan` 作为对象传入。报告中 `current` 来自当前配方，`reference` 来自参考图和默认配方，`candidate` 来自以 `baseRevision` 为基线的候选方案。未传 `plan` 时 `candidate` 为 `null`。三个结果都用最长边至多 512 像素的 sRGB 成片，每张分别标明实际输入分类和解码器。

`shadows`、`midtones`、`highlights` 按编码后 luma 的 `0.25` 和 `0.70` 分段，`pixelRatio` 是该段的全图面积占比。`neutralRatio` 是段内 RGB 最大通道减最小通道小于 `0.08` 的比例，`hueRatios` 是同一段内 12 个 30° 色相桶的比例。第一个桶是 `[0°,30°)`，红色接近 `360°` 的部分落在最后一个桶。一个有像素的段里，中性比例与色相桶合计约为 1。空段各项为 0。报告用于看整体分布，聚焦点、肤色和局部过渡交给画面确认。

<a id="paired-sampling"></a>

### 8.5 给两张图的对应区域取样

先用全图报告读影调。然后在两张图中分别挑同一视觉角色，比如白衣受光面、肤色中间调、暗部天空。坐标可以不同，材质、光向和该区域在画面里的作用尽量可比。以肤色为例，如果参考图的 `L*` 更高，先确认光线方向和遮挡，再尝试单独调整主体的明暗。之后回查中性区域与皮肤的色度差。参考图中的深蓝外套换成了红外套时，可以对照明度和相对反差，保留各自的固有色。 [课程第 17 项，16:45](https://www.bilibili.com/cheese/play/ep72466) · [课程第 32 项，09:40 与 17:35](https://www.bilibili.com/cheese/play/ep72483) · [课程第 33 项，15:18](https://www.bilibili.com/cheese/play/ep72480)

把对应样区存为 `samples.json`。坐标以各自渲染结果左上角为原点，`x`、`y`、`width`、`height` 都用 `0–1` 的归一化比例。

```json
[
  {
    "label": "白衣受光面",
    "current": {"x": 0.45, "y": 0.51, "width": 0.06, "height": 0.05},
    "reference": {"x": 0.32, "y": 0.58, "width": 0.05, "height": 0.05}
  }
]
```

```sh
lumasway compare --project study.photoproj --reference reference.jpg --plan draft.json \
  --strength 0.5 --samples samples.json --json
```

MCP `compare_grading` 接收相同结构的 `samples` 数组。候选默认沿用 `current` 的坐标，裁切或旋转后请用 `candidate` 矩形指定对应位置。每个样区回传实际 `pixelCount`、线性光域取平均后再编码的 `meanSrgb`、同一颜色的 `labD65` (`L*`, `a*`, `b*`) 和 `chroma`。`hueDegrees` 是该 Lab 颜色的 LCh 色相角。色度低于 1 时该角度返回 `null`。比较两个 Lab 值时使用相同参考白点和色彩管理路径。样区运算发生在最长边至多 512 像素的成片上，跨边缘或较小的区域需要对照画面读数。挑同一白衣内部的两块样区，比较处于阴影的一块是否保有相对明暗和自然的色偏。

### 8.6 同一套青橙关系，三种不同场景

| 场景 | 先做的试验 | 复核点 |
| :--- | :--- | :--- |
| 城市夜景 | 保住灯与湿地反光的层次，少量青色给暗部，让招牌继续提供暖色。 | 霓虹字仍可辨认，暗部保留街面或建筑轮廓。 |
| 阴雨街景 | 先维持亮灰基调。将背景偏色轻轻收拢，让原有的雨衣或路灯成为暖色小面积聚焦点。 | 看灰路、雾气和雨衣边缘。阴天本身的柔和反差可以保留。 |
| 环境人像 | 先核对脸的受光与肤色，在背景原有冷色带上动 HSL，谨慎使用全局冷暖和青色阴影。 | 对照肤色、眼白、衣物和发丝边缘，确认同色物体没有跟着发生不需要的改变。 |

把目标再写成一句可核对的话，例如「背景比初稿冷，雨衣仍是全图最清楚的暖色，灰路和脸保持自然」。保留 50% 和 100% 强度两张预览，用这句话加上输出尺寸下的观感决定是否提交配方。

<a id="scene-presets"></a>

### 8.7 按拍摄条件选预设

先找现场已有的光线和颜色。以暮色街道为例，想留下深蓝天空和暖色窗灯，先试「蓝调时刻」。如果视线应该落在一把红伞上，再从原来的版本单独试「街头一点红」。把两版都降到 50%，对照伞面、肤色和路面反光。后者按色相调节全图，红衣路人也会一起变化。

| 题材 | 可以先试 | 放大后检查 |
| :--- | :--- | :--- |
| 旅行与日常 | 日光反转片、拍立得日记 | 白云的明暗过渡、阴影里的肤色 |
| 城市与现场演出 | 正午建筑、冷钢留银、街头一点红、蓝紫舞台 | 屋檐的光晕、钢架暗部、其他红色物件、灯下人脸 |
| 花卉与静物 | 樱花薄粉、窗边食光 | 花脉、白瓷边缘、木纹 |
| 季节与光线 | 晨雾层峦、雪地微光、枫林秋色、蓝调时刻、银河暗夜 | 近景剪影、脚印、红叶与星点 |
| 印相 | 铂金柔调、蓝晒印相、暖褐盐纸 | 纸白、暗部纹理与中间调的颜色 |

三套印相预设在满强度下都会清除三段染色和当前 LUT 的应用，项目仍保留已导入的 LUT。铂金柔调把饱和度降到 `-100` 并重置 RGB 通道曲线。蓝晒印相和暖褐盐纸分别用 `-97` 和 `-95` 保留少量原色，再用 RGB 通道曲线着色。已有调整会影响最终效果，先看变更清单。

在 Mac 预设库搜索名称，点信息按钮查看参考出处。命令行用 `preset list` 查看同一份目录。以下示例对已有项目试算 50% 强度的蓝调时刻，返回参数变化，项目版本保持不变。

```sh
lumasway preset list --json
lumasway preset apply --project study.photoproj --preset blue-hour --strength 0.5 --dry-run --json
```

新增 32 套配方由弄影独立设计。公开资料用于研究色彩和光线，例如 [Kodak 的日光反转片说明](https://www.kodak.com/en/still-film/product/professional/ektachrome-e100-film/)、[Adobe 的窗光静物练习](https://lightroom.adobe.com/academy/genres/food/window-light)、[Tom Bol 的秋色摄影](https://www.nikonusa.com/learn-and-explore/c/tips-and-techniques/autumn-impressions-tips-for-photographing-fall-color)和[美国国家美术馆收藏的蓝晒作品](https://www.nga.gov/artworks/136408-untitled)。这些配方提供相近的视觉方向，未引入第三方预设文件或 LUT。

<a id="preset-study"></a>

在[风格对比](style-review.zh-CN.md)中查看原有光色与建议强度的实测差异。刻意保留的剪影可以超出参考范围。

### 8.8 从社区照片与摄影教程学会手调

把参考照片拆成三个问题。哪些条件必须在拍摄时具备？哪些颜色和明暗可以在后期分开？哪个细节一旦消失就应该降低强度？下表中的数字都是弄影的参数，按 100% 强度、默认配方列出重点。教程提供题材和思路，创作者未提供或背书这些参数。视频条目只参考公开标题和简介。

| 类别与预设 | 观察与手调练习 | 限制与复核 |
| :--- | :--- | :--- |
| 人像 · 千禧直闪、林间人像 | [复古 CCD](https://www.bilibili.com/video/BV1oX4y1o75i/)适合已有直闪的合照。先调高光 `-37`，再加对比 `+16`。[树荫人像](https://www.bilibili.com/video/BV1jK411879r/)从绿色饱和度 `-32`、明度 `-12` 和橙色明度 `+9` 开始。 | 看额头反光、绿色衣物和面部反射光。 |
| 人像 · 日光深肤人像、逆光发丝 | [Tara Pixley](https://lightroom.adobe.com/learn/tutorial/f5bb3d83-04bc-460b-8470-6e83111eb253)的自然光人像适合练习保留肤色深浅。阴影 `+12` 后检查面颊。[逆光](https://lightroom.adobe.com/learn/tutorial/ba43a0d0-705d-4a25-9683-5f8f7b540173)可试阴影 `+44`、高光 `-44`。 | 同时看头发和背景，避免全图暗部提得太平。 |
| 夜景 · 赛博霓虹、长曝光车轨 | [霓虹](https://www.bilibili.com/video/BV1JT4y1M7WA/)用蓝色色相 `-30` 和紫色色相 `+27` 分开冷暖灯牌。[车轨](https://lightroom.adobe.com/learn/tutorial/8bed2c6e-3daa-47cb-bcf0-ab4f7028772f)先压高光 `-39`，再提红色明度 `+10`。 | 需要现场已有彩灯或长曝光光迹。检查灯字、车轨边缘。 |
| 街头建筑 · 雨窗街景、街头撞色 | [500px 雨天练习](https://iso.500px.com/10-rainy-day-photo-tricks/)用对比 `-9` 和纹理 `+17` 分别处理雾气与水滴。[Flickr 彩色街拍](https://blog.flickr.net/all/2026/11/18/in-frame-with-flickr-chasing-color/)可试蓝色明度 `-14`、黄色饱和度 `+12`。 | 水滴要有焦点，色块需要原图有明确边界。 |
| 旅行 · 海岛浅湾、浅海珊瑚 | [海面](https://www.bilibili.com/video/BV1ku4y1G7qW/)用青色明度 `+16`、蓝色明度 `-9` 分出水深。[水下](https://dan.org/alert-diver/article/recovering-color-in-underwater-photography/)则试抬红通道中段、降蓝通道中段。 | 海面调色也影响天空。水下校色依赖原图尚存的红色信息。 |
| 旅行 · 敦煌沙脊、夏日明信片 | [储卫民的沙漠实拍](https://chuweimin.com/tutorials/a/dunhuang-desert-sandstorm/)适合从对比 `+17`、纹理 `+15` 读沙纹。[夏日街景](https://fujixweekly.com/2024/06/04/california-summer-fujifilm-x100vi-x-trans-v-film-simulation-recipe/)用曝光 `+0.25 EV` 和高光 `-35` 提亮建筑。 | 平光缺少的沙丘投影无法补出。检查白墙的纹理。 |
| 美食静物 · 暗调可可、白底商品 | [暗调甜品](https://twolovesstudio.com/blog/modifiers-for-food-photographers/)试橙色明度 `-10` 和纹理 `+14`。[白底产品](https://www.bhphotovideo.com/explora/photography/tips-and-solutions/tips-for-clean-backgrounds)试白色 `+14`、高光 `-20`。 | 暗盘边缘仍要可辨。背景布光不均需要局部修正。 |
| 胶片 · 反转负冲、单色 · 剪纸黑白 | [反转负冲](https://fujixweekly.com/2018/10/15/my-fujifilm-x100f-cross-process-film-simulation-recipe/)用 RGB 曲线给暗部加绿、亮部减蓝。[剪影](https://www.nikonusa.com/learn-and-explore/c/tips-and-techniques/how-to-shoot-a-silhouette)用饱和度 `-100`、阴影 `-35` 和主曲线压暗形体。 | 前者会影响肤色。后者需要清晰的逆光轮廓，满强度重置已有染色、RGB 通道曲线和 LUT。 |

复现完整步骤时，用 `lumasway preset list --json` 在 `result.presets` 中找到预设 ID。按 `operations` 里的控件和值逐项调整，`reset` 表示恢复默认值。曲线点使用 0–1 输入与输出坐标，三段分级色相使用角度，曝光使用 EV。以同一版本为起点，对照预设预览和手动结果。

<a id="featured-looks"></a>

### 8.9 INS 风与摄影师系列

在 iPhone 的「风格」里连续横滑。A01–A10 对应 INS 风，B01–B10 对应摄影师系列。同一张照片先试 50% 强度，再看满强度。点「配方」查看名称、参数变化和出处。两组共 20 款，由弄影独立设计。摄影师姓名用于标注灵感来源，作者未提供参数或背书。拍摄时的光线、取景和瞬间仍由原片决定。

| 原片条件 | 推荐预设 | 对照时看哪里 |
| --- | --- | --- |
| 窗边、柔光、浅色衣物 | A01 燕麦奶油、A02 蜜桃柔光、A03 抹茶拿铁 | 对照白瓷、肤色和叶脉。[浅色人像](https://www.adobe.com/products/photoshop-lightroom/lightroom-presets/portrait.html)里尤其要保留脸部轮廓。 |
| 晴天、硬光或逆光 | A04 薄荷泳池、A05 落日蜂蜜、A09 晒褪胶卷、A10 汽水果冻 | 先看水面和发丝高光，再看颜色。[VSCO 的直射光案例](https://vsco.co/archive/journal/new-vsco-cam-presets-available-now)和 [Adobe 的褪色处理](https://www.adobe.com/learn/lightroom-cc/web/photo-editing-instagram-lightroom-mobile)适合对比。 |
| 暗背景、金属或夜灯 | A06 暗樱桃、A07 冷银街拍、A08 午夜牛仔 | 看红色表面纹理、金属边缘和蓝色阴影里的噪点。 |
| 街景中有小色块或强烈日照 | B01 莱特·红伞、B04 埃格尔斯顿·浓彩、B05 韦伯·烈日、B06 肖尔·公路 | [莱特](https://www.saulleiterfoundation.org/biography)让人留意雨窗后的一点颜色。[韦伯](https://www.magnumphotos.com/arts-culture/las-calles-in-the-spirit-of-youth/)的练习重点是强光与深影。比较红色面积和阴影中的人脸。 |
| 水面、暮色或环境人像 | B02 川内伦子·微光、B07 格鲁亚特·海岸、B09 迈耶罗维茨·暮色、B08 麦柯里·红绿 | 比较[微光](https://rinkokawauchi.com/publications/430/)与[暮色](https://www.joelmeyerowitz.com/publications-/cape-light-new-edition)的灰阶。红绿人像要留意肤色反光。 |
| 斜射光或极简海景 | B03 何藩·斜阳、B10 杉本博司·海平线 | 一款拉开人影和亮雾，另一款弱化碎浪。满强度均清除分级染色、RGB 通道曲线和当前 LUT，不删除 LUT 文件。 |

在同一个项目上分别试算，保留原有修订。

```sh
lumasway preset apply --project study.photoproj --preset ins-oat --strength 0.5 --dry-run --json
lumasway preset apply --project study.photoproj --preset leiter-umbrella --strength 0.5 --dry-run --json
```

## 九、参考文献与版权溯源声明

本指南的方法论由 LumaSway 团队基于光学与色彩科学第一性原理独立编写，并综合参考了以下摄影师、教育者、开源社区与行业经典著作的核心思想。所有参考来源均保留明确归属；如需深入学习原文或完整视频，请直接访问原作者主页支持原创：

1. **Thomas看看世界（储卫民 / Thomas Chu）**，《后期调色全靠感觉？浅谈主色调、聚焦色和辅助色理论在摄影后期中的应用》，图虫：<https://thomaskksj.tuchong.com/t/46608705/>（主色调 / 聚焦色 / 辅助色功能理论、冷暖对比与「先影调后色彩」核心思路）
2. **JustYøu**，《【值得收藏】全网终于有人把后期调色说清楚了！摄影调色没思路？这个视频帮你建立完整的调色体系》，YouTube：<https://www.youtube.com/watch?v=CrOHvPpduag>（影调定骨架 / 色彩定基调 / 风格塑灵魂三层体系、肤色保护与告别盲目套预设的方法论）
3. **Great Big Photography World**, *Photo Editing Workflow Tutorial: 101 Guide*: <https://greatbigphotographyworld.com/blog/photo-editing-workflow-tutorial>（从构图裁切、白平衡、曝光、反差、色彩、局部锐化/降噪到输出的系统化工作流顺序）
4. **Alexis Van Hurkman**, *Color Correction Handbook: Professional Techniques for Video and Cinema* (Peachpit Press)（一级影调先于一级校色、一级与二级调色分离、示波器/直方图优先的影视调色标准范式）
5. **Ansel Adams**, *The Negative* (Little, Brown and Company)（Zone 0–X 分区曝光体系与明度锚点理论）
6. **darktable Project**, *Scene-Referred Workflow & Color Balance RGB Documentation*: <https://docs.darktable.org/>（线性光域与显示域分离处理的开源影像管线实践）
7. [弄影调色知识库](../../knowledge/grading-styles.json)记录了 100 套内置预设的参数、用途、注意事项与参考来源。
