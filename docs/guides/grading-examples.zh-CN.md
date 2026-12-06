# 弄影调色案例练习

[English](grading-examples.md) · [第一性原理指南](color-grading-first-principles.zh-CN.md) · [课程逐节核验](thomas-color-course-audit.md)

一张逆光人像和一张夜景剪影都可能有偏低的中位亮度。前者要看脸能否读清，后者要看暗形是否完整。场景决定测哪一处、要不要改，以及改到哪一步停。下面的数值是试调起点。用自己的照片练习时，按“画面线索 → 一次小改动 → 对照检查”走一轮，再决定是否加第二个控件。

## 从光线和影调入手

| 例子 | 画面线索与第一步 | 前后对照 |
| :--- | :--- | :--- |
| 01 · 窗边逆光人像 | 窗外已有亮云，脸偏沉。先试 `light.shadows +20`，必要时加 `light.highlights -15`。 | 在脸颊和窗外分别观察。脸部阴影要能读出起伏，窗外还有纹理，发际线边缘没有灰圈。 |
| 02 · 雪地白衣 | 雪和外套都在亮端，画面本来就是高调。试 `light.highlights -15`，从有纹理的布料和雪面判断需要压多少。 | 亮面仍应看起来是白的，衣服和雪地能分开。太阳反光可以接近纯白。 |
| 03 · 落日剪影 | `lumaP50` 偏低，人物轮廓清晰。先保留曝光，试 `light.highlights -10` 检查晚霞层次。 | 人物与背景之间的轮廓仍完整，云缘保持余晖，暗部没有被打开到显出无关杂物。 |
| 04 · 薄雾河岸 | 远岸的低反差表现了空间深度。以 `light.dehaze 0` 为基准，对比 `+8` 的版本。 | 近岸能看清，远岸仍比近岸淡。若两层岸线变成同样深，选较轻的版本。 |
| 05 · 窗光与台灯 | 同一张白桌布在窗边偏蓝，在灯下偏黄。以主体所在的光线作为白平衡基准，栅格试 `color.warmth` 或 `color.tint` 的小幅调整，RAW 用 `wb.kelvin` / `wb.tint`。 | 在两处各取一块桌布。看主体一侧是否自然，也确认另一侧仍保留可理解的光源差异。 |
| 06 · 亮边改变了直方图 | 画面右侧一条白墙占比大，裁切后主体几乎也没变。用候选 `geometry.crop` 改构图，再对照成片统计。 | `nearWhiteRatio` 下降可能只来自面积变化。在相同物体取样，核对物体的读数和全图读数各说明了什么。 |

## 用色彩分离主体

| 例子 | 画面线索与第一步 | 前后对照 |
| :--- | :--- | :--- |
| 07 · 橙衣与肤色互相抢 | 衣服和皮肤都落在相近的橙色带。可以先小幅试 `hsl.orange.sat -8`，同时留意两块区域。 | 若脸显灰而衣服仍抢眼，将橙色带恢复。要进一步独立压衣服，需要能按位置选区的蒙版。 |
| 08 · 蓝影与白墙 | 白墙高光接近中性，只想让背阴一侧偏冷。试 `grading.shadows.hue 205` 和 `grading.shadows.sat 12`。 | 比较墙的明、暗样区。暗面偏蓝一些，亮面保持近中性，交界处不出现明显色带。 |
| 09 · 树叶和同色衣服 | 想压荧光绿，人物绿外套也在同一色带。试 `hsl.green.sat -12`，再看黄绿叶片有没有漏掉。 | 植被退到背景，外套仍保有该有的颜色。若全局 HSL 牵连太大，留给可按位置选择的编辑步骤。 |
| 10 · 街头红灯有亮度没纹理 | 红招牌整体看起来不白，红通道可能已接近上限。先试 `light.highlights -15`，同时看字边和招牌内部。 | 分开检查整图近白面积和红色细节。只有边缘清楚、内部仍是一片平色时，可能已没有可恢复的细节。 |
| 11 · 灰金建筑 | 黄铜门把手已有暖色，立面杂蓝与它竞争。先试 `hsl.blue.sat -18`，保持门把手的饱和度。 | 门把手应靠对周围的相对反差显出，铜面亮斑还能看出材质。灰蓝立面可以保留轻微色度。 |
| 12 · 彩色底片转黑白 | 编辑历史里已有青色阴影、RGB 通道曲线或 LUT。把 `color.saturation` 设为 `-100` 后，检查后续操作是否重新引入色彩，按需重置。 | 从远离边缘的暗面、中间调与高光各取一块，看 `chroma` 是否接近零。再调整 `curve.master`，检查脸和衣服的灰阶是否分开。 |

## 比较参考图与输出版本

| 例子 | 画面线索与第一步 | 前后对照 |
| :--- | :--- | :--- |
| 13 · 高调参考仍有深黑 | 参考人像背景很亮，头发很深。用 `lumaP50` 看基调，再分开取背景、脸和头发，比较三个区域的 `L*` 次序。 | 若脸已经够亮，先处理背景与端点。保留头发层次，同时检查参考图的亮背景是否来自不同光线。 |
| 14 · 红外套对深蓝外套 | 两张参考构图相似，外套固有色不同。对照外套与环境的 `L*` 差、边缘可读性和相对色度。 | 外套应在画面里承担相同的视觉角色，红与蓝保持各自的色相。 |
| 15 · 同一套旅行组照 | 两张都是阴天旧街，一张亮墙多，另一张深木墙多。各自在灰石路和暖色门面取样，再比较两处的明暗与冷暖关系。 | 能从一张读到另一张的共同色彩选择，同时保留不同材质带来的整体直方图差异。 |
| 16 · 网页图与广色域交付 | 同一配方导出 sRGB JPEG 与 Display P3 16 位 TIFF。各自在支持 ICC 的查看器里打开，对照饱和招牌与中性石材。 | 两个导出都应带对应 ICC。若网页预览与本地不同，先核查输出色域、配置文件和查看环境，再调整配方。 |

<a id="color-chart-labs"></a>

## 用同一组色卡跑四个练习

两张图是专为练习制作的 96 × 64 像素色卡。参考卡把灰与蓝的样区交换了位置，也换了各自的颜色。同一素材可以验证曝光响应、暗部染色、取样坐标和提交后的导出。运行需要已安装的 `lumasway` 和 Python 3，不需要课程素材或联网。

| 当前色卡 | 参考色卡 |
| :---: | :---: |
| ![上排是蓝、灰、白，下排是深灰、橙、绿](assets/grading-source.png) | ![上排是灰、蓝、白，下排是深灰、橙、绿](assets/grading-reference.png) |

### 准备项目、样区和候选方案

从仓库根目录运行。每轮练习使用新的临时目录，三个候选方案都基于创建项目时的版本 0。

```sh
grading_lab=$(mktemp -d)
cp docs/guides/assets/grading-source.png "$grading_lab/source.png"
cp docs/guides/assets/grading-reference.png "$grading_lab/reference.png"
cd "$grading_lab"
lumasway project create --input source.png --project lab.photoproj --json > project.json
python3 - <<'PY'
import json
from pathlib import Path

project = json.loads(Path('project.json').read_text())['result']

def write_json(name, value):
    Path(name).write_text(json.dumps(value, indent=2) + '\n')

def region(x, y):
    return {'x': x, 'y': y, 'width': 0.12, 'height': 0.18}

samples = [
    {'label': 'sky',   'current': region(0.10, 0.12), 'reference': region(0.44, 0.12)},
    {'label': 'gray',  'current': region(0.44, 0.12), 'reference': region(0.10, 0.12)},
    {'label': 'paper', 'current': region(0.77, 0.12), 'reference': region(0.77, 0.12)},
    {'label': 'shade', 'current': region(0.10, 0.65), 'reference': region(0.10, 0.65)},
]
write_json('samples.json', samples)

rotated_samples = []
for sample in samples:
    r = sample['current']
    candidate = {'x': 1 - r['y'] - r['height'], 'y': r['x'],
                 'width': r['height'], 'height': r['width']}
    rotated_samples.append({**sample, 'candidate': candidate})
write_json('rotated-samples.json', rotated_samples)

edits = {
    'exposure': {'light.exposure': 1.0},
    'cool-shadows': {'grading.shadows.hue': 205, 'grading.shadows.sat': 18},
    'rotate': {'geometry.rotate90': 90},
}
for name, controls in edits.items():
    plan = {
        'schemaVersion': 1,
        'assetId': project['assetId'],
        'baseRevision': project['currentRevision'],
        'requestId': f'grading-lab-{name}',
        'operations': [{'op': 'set', 'id': key, 'value': value}
                       for key, value in controls.items()],
    }
    write_json(f'{name}.json', plan)
PY
```

### 练习 A · 曝光翻倍，高光会怎样

同一个 `+1 EV` 方案分别以 0%、50%、100% 渲染，比较 `gray` 和 `paper` 的 `meanSrgb`。50% 对应 `+0.5 EV`。用 `candidate.nearWhiteRatio` 看接近白色的面积。

```sh
for strength in 0 0.5 1; do
  lumasway compare --project lab.photoproj --reference reference.png \
    --plan exposure.json --strength "$strength" --samples samples.json \
    --json > "exposure-$strength-report.json"
done
lumasway preview --project lab.photoproj --plan exposure.json \
  --strength 0.5 --out exposure-preview.png --json
```

0% 的候选与当前报告相同。灰块的信号在 100% 时于线性光域翻倍，显示编码值从 `0.502` 升到 `0.688`。纸块在 50% 时已经触到显示白点，再加曝光仍能提亮灰色，纸块已用完余量。

| 计划强度 | 灰块 sRGB | 纸块 sRGB | 全图 `nearWhiteRatio` |
| :--- | ---: | ---: | ---: |
| 0% | 0.502 | 0.949 | 0.0% |
| 50% | 0.588 | 1.000 | 16.7% |
| 100% | 0.688 | 1.000 | 16.7% |

### 练习 B · 同一份配方给不同明暗多少青色

比较 `shade` 和 `paper` 的 `labD65`，把暗部与白纸分别当成受影响对象和保护对象。`labD65` 数组的第三项 `b*` 越低，颜色越偏向蓝轴。

```sh
lumasway compare --project lab.photoproj --reference reference.png \
  --plan cool-shadows.json --samples samples.json --json > cool-shadows-report.json
```

`shade` 的色度上升，`b*` 从约 `0.00` 降到 `−3.83`，白纸的 Lab 读数保持一致。阴影色轮按像素的明暗范围加色。换成人像时，深色头发或落在同一影调范围里的皮肤也要回看。

### 练习 C · 配方转了 90°，取样要跟上

两次比较用相同的旋转方案和相同的参考图，只改变候选图的取样矩形。顺时针转 90° 时，矩形左上角从 `(x, y)` 变成 `(1 − y − height, x)`，新宽和高互换。

```sh
lumasway compare --project lab.photoproj --reference reference.png \
  --plan rotate.json --samples samples.json --json > fixed-coordinates.json
lumasway compare --project lab.photoproj --reference reference.png \
  --plan rotate.json --samples rotated-samples.json --json > rotated-coordinates.json
```

先看 `candidate.width` 和 `candidate.height` 是否从 `96 × 64` 变成 `64 × 96`。固定坐标报告里 `sky` 可能已经量到另一个色块。用旋转后的矩形测量，`sky` 的颜色与当前图一致。参考图的坐标仍指向右移后的蓝块。

### 练习 D · 把复核过的方案写入版本

在上述预览和对照结束后，从仍处于版本 0 的练习项目继续。先验计划和试提交，再以 50% 强度提交并导出两种色域。最后撤销这次提交。

```sh
lumasway recipe validate --project lab.photoproj --plan exposure.json --json
lumasway recipe apply --project lab.photoproj --plan exposure.json \
  --strength 0.5 --dry-run --json
lumasway recipe apply --project lab.photoproj --plan exposure.json --strength 0.5 --json
lumasway export --project lab.photoproj --out lab-srgb.jpg --format jpeg --color-space srgb --json
lumasway export --project lab.photoproj --out lab-p3.tif --format tiff16 --color-space display-p3 --json
lumasway history undo --project lab.photoproj --json
lumasway inspect --project lab.photoproj --json
```

试提交返回 `applied: false`。正式提交得到版本 1，曝光为 `+0.5 EV`。撤销后的记录新增版本 2，曝光恢复为 0。两个已导出的文件保留提交时的成片。macOS 可用 `sips -g profile -g bitsPerSample lab-srgb.jpg lab-p3.tif` 核查两个文件的 ICC 和每通道位深。

实测环境为 macOS 26.6.2 arm64、LumaSway 0.1.1。用上面的两张合成 PNG 跑完四个练习，核对了曝光和 Lab 读数、旋转后的样区、提交与撤销、两个导出的 ICC 和位深。原片字节在整个流程中一致。
