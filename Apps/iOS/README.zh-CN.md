# 弄影 iOS

[English](README.md) · [交互设计](../../docs/planning/ios-app-design.zh-CN.md) · [胶片和污点修复参数](../../docs/guides/studio-probes.zh-CN.md)

首次打开时，左右拖动街景上的分界线，可比较彩色原片和铂金柔调。点 **＋ 导入照片**，从相册选择一张照片。点底部 **曝光** 调整亮度，点 **完成** 保存，再点右上角的 **导出**。

[首次打开](../../docs/guides/assets/studio/phone-start-zh-CN.jpg) · [风格库](../../docs/guides/assets/studio/phone-gallery-zh-CN.jpg) · [两种强度](../../docs/guides/assets/studio/phone-compare-zh.jpg) · [横屏精调](../../docs/guides/assets/studio/phone-histogram-zh.jpg) · [选择导出版本](../../docs/guides/assets/studio/phone-version-zh-CN.jpg) · [跨端验收](../../docs/planning/studio-workspace-verification.md)

主按钮下方依次是 **批量导入**、**文件**、**无线导入** 和 **更多**。点 **更多** 可以预选文件夹中的照片、导入相册 RAW 原片或恢复项目。

如果首页显示 **接入大模型**，点它即可选择服务商。按提示配置自己的 API Key，保存后打开照片，在 **Agent** 里试试「提亮阴影，保留天空细节」。点 **×** 可隐藏提示，之后仍可从 **设置 → Agent 服务 → 服务商** 进入。手动修图无需接入。

**继续编辑** 按最后编辑时间列出当前范围的所有项目。项目多于一个时，可按名称搜索，空格分隔多个关键词。切到 **候选** 可在选片结果中查找。点缩略图或文件名接着修。点文件名旁的 **…** 可保存副本或删除项目。搜索时的 **全部选片** 仍会打开完整项目库。

**修光影，留真景。** AI 只提修图建议，不生成图片。预览和导出均由本机根据原片与配方渲染。

弄影把风格、手动调整与 Agent 对话放在同一个画布。照片和文件入口创建本地 `.photoproj`，保留导入时的原片字节。最近项目显示上次应用的缩略图。重开后可继续调整、查看历史、撤销或重做。

项目库默认白色。打开照片后，顶部和底部的玻璃控件映出当前预览的颜色。可以在「工具」中调整曝光，再点「原片」查看玻璃与照片一同切换。「只看照片」在白底上展示照片。设置在首页右上角。

点 **批量导入** 从相册选取一组照片，每张照片分别创建一个项目。即使只选一张也会留在首页，可从 **继续编辑** 打开照片，或点 **选片** 比较整组。**文件** 单选时直接打开，多选时批量导入。点 **取消** 会保留已导入的照片。部分导入失败时，提示会列出可获取的失败文件名。关闭提示回到项目库后，仍可点 **重试失败的照片**，只重试失败项。

打开照片时可点 **取消** 回到项目库。打开失败时，点 **重试** 可以重新加载本次所选的照片。

从照片或文件选入 RAW 后，如果原片含可读的相机内嵌 JPEG，弄影会在完整 RAW 解码期间先展示它。加载页会标明「相机内嵌预览」，并提供 **取消**。项目打开后进入编辑器，显示实际使用的解码结果。

如果相册把 RAW 和 JPEG 存为同一张照片，可在 **更多 → 相册 RAW 原片** 逐张导入 RAW，并按系统提示允许访问所选照片。使用有限访问时，可点 **管理相册访问** 添加这张照片，弄影会继续导入。**导入照片** 入口导入系统选片器提供的版本。

在项目卡片菜单中选择 **保存项目副本**，可把可编辑的 `.photoproj` 保存到「文件」。副本包含原片、修订历史、项目 LUT 和灰度蒙版。点「文件」中的项目包，弄影会校验并恢复一份副本。若正在编辑照片，返回项目库后会打开新副本。也可在弄影项目库中选择 **更多 → 恢复项目**。恢复支持内含原片的第 1、2 版可携带项目包，并在最近项目中创建一份独立项目。对于不超过 3600 万像素的 RAW，恢复后立即打开可复用校验时已解码的画面。

当前 iOS 无法解码的 RAW 项目，校验通过后仍会保存在最近项目中。可通过 **保存项目副本** 把完整项目带到支持该格式的设备。如果原片含有可读取的相机内嵌预览，可在解码提示中选择 **创建预览项目**，从版本 0 开始独立编辑。完整 RAW 项目保留原片、历史、LUT 和蒙版。

再次恢复同一原片的副本时，若此前通过校验的会话仍在内存，弄影可以复用 RAW 解码结果。每份副本都会独立校验，编辑和修订历史各自保存。

最近项目中的 **内嵌预览** 标明该项目使用相机内嵌图进行编辑。如果当前 iOS 可以完整解码这张照片，可在项目卡片菜单选择 **用完整 RAW 创建项目**。弄影会校验保留的原片，并打开一个从版本 0 开始的独立项目。原内嵌预览项目保留已有编辑和历史。

恢复项目或准备项目副本时，可点 **取消**。弄影会停止等待文件，并在取消完成后清理临时数据。可以用同一份源文件重试。

<a id="ios-offline-review"></a>

[匹配机内直出、四款内置 FilmSim 胶片和双机校时](../../docs/guides/portable-looks.zh-CN.md)

[摄影技能与预设导入](../../docs/guides/portable-looks.zh-CN.md) · 在 Agent 中选择摄影技能，审阅步骤后加入草稿。Mac 与 iPhone 共用 100 套内置配方，支持批量导入 RapidRAW 与 RawTherapee 预设。

[快速收藏与佳能 CR3 大图预览](../../docs/guides/portable-looks.zh-CN.md)

## 离线选片

在 **继续编辑 → 选片** 中查看原片。点右上角的条件按钮，可调整目标张数、分组、每组上限和细节区域。勾选多个分类时，自动候选须同时满足这些条件。点照片查看入选原因、备选帧和预览细节，可锁定、排除或恢复自动选择。锁定片超过配额时，先提高上限或解锁部分照片。

想从街拍中找构图相近的画面，可点 **查找相似照片** 并将配色权重降到 25%。切到 **候选** 核对清单，再点 **保存候选**。项目库只记住最近保存的一份清单，重启后可切回 **候选**。锁定、排除和筛选条件仅在本次选片中有效，原片和编辑历史保持不变。

在 **更多 → 文件夹预选** 选取直接存放照片的文件夹。子目录不参与扫描，RAW 和 JPEG 分开选择。点 **核对导入** 查看文件名，确认导入后才复制到新项目。中途停止会保留已完成的项目。在同一页面重试只处理剩余项。点 **查看已导入照片** 可将成功导入的项目保存为最新候选。

## 从 Wi‑Fi 相机导入

1. 将 iPhone 与支持 FTP 发送的相机或其他设备接到同一可信 Wi‑Fi。点首页的 **无线导入 → 开启 Wi‑Fi 接收**。
2. 在 Sony α7C II 的 **网络 → FTP 传输 → FTP 传输功能 → 服务器设置** 中填入弄影显示的主机、端口、用户名和密码。启用被动模式，使用根目录，关闭安全协议。本次 FTP 传输未加密，发送时请保持弄影接收页面打开。 [Sony α7C II FTP 设置](https://helpguide.sony.net/di/ftp_2360/v1/zh-cn/contents/FTP_server_registration.html)
3. 开启相机的 **FTP 功能**，选择发送 RAW、JPEG 或两者。进入 **FTP 传输** 后，在选择步骤按 **Fn** 逐张挑选。回到弄影勾选收到的文件，导入到 **继续编辑**。RAW+JPEG 会显示为两个文件。关闭面板会清除未导入的临时文件。 [Sony 批量选片](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/batch_transfer.html) · [Sony 文件类型设置](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/target_file_setting.html)

要在下次打开 App 时继续使用同一密码，请在开启接收前打开 **沿用相机密码**。密码保存在这部 iPhone 的钥匙串里。停止接收后关闭此开关，弄影会删除保存的密码并生成新密码。Wi‑Fi 主机地址变化时，请更新相机上的地址。

相机重传已完整接收的照片时，只要导入面板还开着，文件名和内容完全相同的照片就只出现一次。在同一面板停止并重新开启接收也适用。

接收页显示正在传送的文件名和已接收的数据量。iPhone 在前台接收文件期间会保持亮屏。如果传输时离开 App，回来后开启 Wi‑Fi 接收，再从相机重发 **待重新发送的照片** 中列出的文件。每个文件名会保留到这张照片接收完成。已经接收完成的照片仍可勾选导入。点缩略图可查看大图并选中照片。RAW 含可读的相机内嵌图时会用它预览。

接收端使用 iPhone 当前 Wi‑Fi 的 IPv4 地址。如果网络断开或地址变了，请重新开启接收，并在相机 FTP 设置中核对新的主机地址。已收完的照片会保留在当前面板中，未收完的文件可从相机重发。

如果接收时 iPhone 存储空间不足，列表会标出需要腾出空间后重发的文件。弄影清理未传完的文件，已完整接收的照片仍可导入。

支持的 TIFF 类 RAW、CR3 或 RAF 容器若声明了尚未收到的图像数据，接收页会把该文件列入 **待重新发送的照片**。检查只读取容器信息，无需完整解码原片。

选片时，弄影会在临时收件箱中为支持的 Sony ARW 和 JPEG 准备项目，相机可以继续发送下一张。点 **导入所选** 后，已准备好的项目随即进入最近项目。若文件仍在准备，导入会等待它完成。项目卡片先显示相机缩略图，首次打开时从原片渲染，并更新卡片。尺寸较大的 JPEG 及需要其他解码器的文件沿用常规导入流程。

批量选片可点 **全选**。导入时会显示进度，可随时点 **停止导入**。已入库的照片保留在最近项目中，未完成的照片继续留在面板里并保持选中，可以再次导入。无法读取的文件会在文件名下标为 **导入失败**，其他照片仍可继续导入。

接收端支持被动 FTP 与 IPv4 主动 FTP，优先使用被动模式。主动模式下，iPhone 会向已登录的同一台相机建立数据连接。Nikon Z8 的选项是 **PASV 模式**，Canon EOS R5 Mark II 的选项是 **被动模式**。Fujifilm 手册也记录了配备 FT‑XH 的 X‑H2S 的 FTP 传输。Sony α7C II 是首个真机验收目标。 [Nikon](https://onlinemanual.nikonimglib.com/z8/en/nwm_connect_to_ftp_server_354.html) · [Canon](https://cam.start.canon/en/C017/manual/html/UG-06_Network_0170.html) · [Fujifilm](https://fujifilm-dsc.com/en/manual/x-h2s_connection/overview_usage/ftp_upload/index.html)

使用主动 FTP 时，首次发送可能触发 iOS 的「本地网络」授权提示，请允许访问。如果权限已关闭，可在相机接收面板点 **打开系统设置** 开启。返回弄影后按需重新开启接收，再从相机重发 **待重新发送的照片** 中的文件。相机有被动 FTP 选项时，也可以使用被动模式。 [Apple 本地网络隐私说明](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

## 在 iPhone 模拟器运行

需要 Apple Silicon、Xcode 的 iOS SDK 和模拟器、XcodeGen，以及带 iOS 标准库的 Rust 工具链。最低系统为 iOS 27.0。

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
xcodegen generate --spec Apps/iOS/project.yml
open Apps/iOS/LumaSway.xcodeproj
```

在 Xcode 选择 `LumaSway` scheme 后运行。构建阶段会自动编译 Rust 静态库。使用独立 Rust 工具链时，可让 Xcode 构建进程读取 `LUMASWAY_RUST_BIN`，其值指向同时含 `cargo` 和 `rustc` 的目录。真机运行还需要可用的 Apple Development 签名和设备连接。

`AppStore` 构建关闭 Agent 连接，并在局域网权限提示中说明相机接收。`Debug`、`Release` 和 `AppStoreBYOK` 构建在真机上按 StoreKit 商店地区启用外部服务，中国大陆限五个固定服务，未知店面停用。模拟器默认美国店面，使用 `LUMASWAY_TEST_STOREFRONT=CHN` 测大陆路径，传入 XXX 测关闭路径。打开相机帮助可获取最新说明，离线时显示包内版本。[上架准备](Release/README.zh-CN.md)

## 编辑和导出

- 打开最近项目可继续编辑。通过卡片菜单选择并确认 **删除项目**，可从弄影清除本机项目、编辑记录和导入副本。源照片由「照片」或「文件」管理，导出文件由所选的保存位置管理。
- 编辑器打开时读取当前配方和上一条修订。**历史** 先显示最近的记录，滑到列表末尾点 **加载更早的编辑** 即可查看旧版本。
- 打开较慢的项目时，顶部会标明正在显示「已保存的项目缩略图」还是「相机内嵌预览」。轻点右上角的 **取消** 可回到项目库。进入编辑器后再看文件名下的来源，只有 iOS 能解码该格式的 RAW 原片时才能完整显影。
- 短时间内再次打开小尺寸照片时，弄影可复用已解码的图像和编辑预览。从编辑器返回时更新当前项目卡片。相机批量导入完成后，直接将新增项目的卡片加入项目库。
- 在辅助功能字号下，「批量导入」「文件」「无线导入」「更多」纵向排列，每张最近项目卡片占一行。项目名称和日期可换行，VoiceOver 可读出名称、原片格式与日期，每张卡片都有独立的操作菜单。
- 从首页的 **导入照片** 或 **文件** 导入。编辑时点顶部的展开箭头可收起工具，只看照片。再点一次即可回到同一份草稿。
- 点画布右上角的 **拍摄信息**，查看原片记录的相机、镜头、曝光、测光等信息。原片有可解析的对焦坐标时，可打开 **显示相机对焦点**。方框会跟随画面缩放、旋转和裁切，点位移出裁切范围时隐藏，导出时不写入照片。
- 点 **风格 → 导入风格**，选择 Lightroom 或 Camera Raw 的 XMP、Photoshop 的 ACV 曲线、RawTherapee 的 PP3、DCP 影调曲线或 RapidRAW 的 .rrpreset。可多选文件批量入库，照片不变。配方页显示转换结果和跳过的参数。仅转换支持的全局调整，局部和 AI 蒙版不会变成全局效果。请先预览，再调节强度并点 **应用风格**。转换后的预设会保存在本机，可跨照片使用，长按缩略图可将其移除。
- 进入 **全部工具 → 色彩 → 自定义 LUT**，导入 1D 或 3D `.cube`、`.3dl`、`.csp` 或 Hald CLUT PNG，新导入的 LUT 默认强度为 85%。调节后点 **完成**。
- 进入 **全部工具 → 色彩 → 灰度蒙版**，选择与未裁切原片方向和宽高比一致的不透明灰度 PNG 或 TIFF。白色应用全部调色，黑色保护原片，灰色按比例混合。可以反相或移除蒙版。照片裁切和旋转会同时作用于蒙版。导入蒙版或需要新版读取器的 LUT 时，项目会升级到第 2 版。
- 打开 **风格**，横滑浏览 100 款内置预设。字母表示系列，数字是系列内的序号。A01–A10 为 INS 风，B01–B10 为摄影师系列。M01–M16 是户外光影，N01–N16 是城市微光。窗边静物试 A01，雨天街景试 B01，先把强度调到 50%。点 **配方** 查看完整名称、当前强度下的参数变化和[原创配方的公开参考资料](../../knowledge/grading-styles.json)。首次预览后，可拖动强度滑块或在画布上横滑，松手就能点 **应用风格**。应用时会核对最后选定的强度，只保存一条修订。强度为 0% 时不能应用。Agent 的 **应用方案** 和 **存为风格** 也使用最后选定的强度。
- 点 **风格 → 风格库**，用编号、名称、分类或来源搜索。试用后重开风格库会保留搜索词，还能继续试同一组结果。点爱心收藏，也可长按横带中的缩略图。收藏保存在这台设备上。预览 A01，等画面就绪后点 **固定 A**，换到 B01，滑动分界线比较两款风格。基础版本未变时，点 **用 A** 可按原强度恢复左侧风格预览，仍要点应用才会保存。**应用 B** 直接保存右侧风格。**取消固定** 清除 A，**分屏** 只切换分隔线。构图变化会清除 A，固定操作不写入历史。
- 点风格或工具上方的直方图按钮，再点 **RGB + Y** 切换到亮度或某个颜色通道。在图内按住拖动读取各档采样比例。分屏时测量右侧的 sRGB 预览。近黑和近白始终指预览亮度 Y 低于 2% 和高于 97% 的比例。
- 打开照片，点 **Agent → 参考图修图**。选「一张成片」或「修前修后」，从照片或文件选图。默认本机分析，点「预览」后展开调整项查看参数、调节方向和数值。单张成片按色彩和影调对色，开启肤色保护。想继续试另一张，点「继续学习风格」或输入框旁的 **＋**。
- 在可用地区接入支持图片输入的模型并允许照片预览后，在同一面板切换到 **视觉模型**。点「附加」，补充要求并核对接收方和全部预览。点照片按钮可移除本次附件。[发送范围](../../docs/guides/ai-providers-and-subscriptions.zh-CN.md#vision-reference)
- 在 **Agent → 修前修后** 分别从「照片」或「文件」选择同一张照片的两个版本，或用当前照片已应用的版本作为修前图。请保持构图一致，宽高比差异不超过 1.5%。弄影在本机估算全局调色，无法还原局部修饰和蒙版。分析结束后删除临时预览，不上传两张照片。
- 在 **Agent → 文字教程** 粘贴中英文调色步骤，例如「曝光 +0.3 EV，高光 -25，阴影 +18，自然饱和度 +10」。本机解析有明确数值的步骤，每次最多 16 KiB。教程原文不会发给模型。已有对话时，点输入框旁的 **+** 选择上述任一方式。
- 在方案详情中勾选调整，调节强度后点 **存为风格**，可将当前数值保存到本机的 **风格** 栏开头，保留自定义名称。保存风格不会应用方案，也不包含 LUT、蒙版、构图或照片元数据。点 **应用** 后进入 **全部工具 → 已调整**，可从当前值继续精调。已调整的工具带有圆点标记。
- 打开照片，底部可直接选 **曝光、冷暖、曲线、裁切**。RAW 原片显示色温入口。点参数旁的星标，下次可从快捷栏直接打开这个工具。
- 在快捷栏上滑或点 **全部工具**，可在半屏面板上方看见完整照片。按光影、色彩、细节或构图浏览，也可搜索当前分类。向上拉可展开面板，点工具进入编辑。在工具箱切换工具会保留本轮调整。点 **已调整** 找回刚用过的工具，双击数值只重置该项。点 **完成** 将整轮调整保存为一个版本，**取消** 则放弃本轮草稿。**导出** 在编辑器右上角。
- 进入 **全部工具 → 色彩 → 分区色轮**，选择阴影、中间调或高光。绕中心移动可调色相，离中心越远，饱和度越高。也可用滑块精调。例如，将阴影设为 215°、18%，高光设为 38°、12%，再点 **完成**，两个影调区一起写入一条修订。
- 手动调整、风格和 Agent 共用 Rust 控件目录和配方。「全部工具」可打开曲线、自定义 LUT 和灰度蒙版。曲线显示 RGB、红、绿或蓝通道的输入分布，可在同一份草稿中切换通道并一次应用。点 **分屏**，拖动分界线查看效果，再点退出。Agent 的分屏按钮位于顶部。在 **拍摄信息** 中打开 **显示直方图** 可查看当前画面的亮度和颜色分布。
- 在 **全部工具 → 裁切与旋转** 中，可先旋转或翻转照片，再选 **4:5** 等比例。裁切按预览中的方向计算。点 **完成** 后合并保存为一条修订，可以一起撤销和重做。
- 选中数值工具后，拖动滑块粗调，再点数值两旁的 **−** 或 **+** 微调。曝光每次变化 0.05 EV，水平校正为 0.5°，RAW 色温为 50 K。最长刻度标出基准值，越过基准值有一次选择触感，抵达范围端点有轻碰反馈。
- 选中数值工具后，将照片缩放到适合画布，并退出 **分屏**。在照片上纵滑，松手选中高亮的参数，再横拖改值。基础调整共用一组参数，专业调整可切换同类别的数值项。也可以点参数名选择，用滑块调节。例如，先横拖提亮曝光，上滑选对比度，再横拖调整对比度。**重置** 作用于所选参数，**取消** 放弃整组草稿，**完成** 保存为一条可撤销的修订。
- 选中风格后，在照片上横拖可调节强度。长按看原片，松手回到预览。双指围绕细节缩放，或双击该处放大至 2 倍。放大后拖动可平移，再次双击回到适合画布。VoiceOver 也可步进缩放或执行 **适合画布**。
- 辅助功能字号下，点「分屏」开关对照画面。调整项名称也跟随系统字号放大。
- Agent 远程请求需要接入模型，参考图和文字教程也可在本机分析。可修改强度、勾选改动后应用。即使正在分屏对比，从方案明细转到手调也会按当前强度和勾选状态带入该项。点 **完成** 后保存手调草稿。发送时记录照片与基础版本，过期方案可重新生成。点停止会保留输入并丢弃晚到的回复。
- 方案卡片跟随撤销和重做更新，包括对话方案与手动调整交替应用的情况。重开项目时可按已保存的配方和修订历史续编，对话从新会话开始。
- 使用辅助功能字号时，对话可独立滚动，输入框留在键盘上方。收起键盘后，照片与对比控件恢复显示。
- **撤销和重做** 在工具页顶部。每次点按或从按下到松手的一次拖动算一步。跨工具也能撤销。回退后做新调整会清空重做。点「完成」后整组进入项目历史，重新打开也能按版本撤销。
- 横屏时左侧保留照片，右侧显示风格、工具或 Agent。手调区上方可点直方图按钮，也能撤销或重做。
- 有待应用的调整时，返回项目或切换模式可选 **应用并继续**、**放弃草稿** 或 **继续编辑**。可以先看历史，换到其他已存版本前要处理草稿。应用方案时如有风险提示，仍需确认。
- **分屏** 开启左右滑动分界线。未固定 A 时，左侧原片沿用当前构图，右侧显示调整结果。拖动分界线不会改变参数。再次点「分屏」退出，长按照片可临时查看原片。
- **曲线** 显示 8×8 网格和当前通道的输入直方图。点按加点，也可以按下直接拖动。松手后随时可以再次拖动，内部点可越过相邻点，两端只改输出。双击内部点或选中后点垃圾桶删除。每条曲线最多 32 个点，含两个端点。点 **分屏** 查看差异，再点 **完成** 合并保存。
- **Agent** 面板上方可选「参考成片」或「修前修后」。点输入框展开编辑，键盘上方仅显示文字和操作。点「完成」收起并保留草稿。「方案步骤」显示最近方案及参数变化，点滑杆进入手调。重新打开项目仅恢复本机步骤记录，不会再次应用。
**中国大陆店面 · 开发候选版**　打开 **Agent → 接入国内模型 · BYOK**，选深度求索、火山方舟、阿里云百炼、智谱或 Kimi 的中国站。仅接受对应开放平台的普通 API 密钥，地址和模型固定。默认每次输入，也可关闭「仅本次使用」以保存到这台 iPhone。服务商可能另行计费。选择 **摄影参数建议** 会填入可修改的曝光、影调与白平衡需求。每次发送和重试都需确认。先在本机查看调整前后的数值和效果，点 **方案步骤** 可逐项调整，再决定应用或放弃。

默认只发指令与编辑摘要，包含画面统计、诊断和主动附带的方案。智谱和 Kimi 可在设置中开启「允许附加照片预览」，再为本次请求手动附图。确认页显示接收方、模型、指令和图片数。当前照片加参考图合计最多三张，每张 JPEG 长边最多 1024 像素并移除 EXIF 与 GPS。图像内容本身仍可能暴露身份或位置。仅在内存中保留最近 30 次成功请求的元数据，可在 **安全与隐私** 查看和清空。切换地区会中止待发请求，不沿用另一地区的配置或密钥。

**其他已支持店面的接入与示例**

- **生成进度与超时**　输入框上方以不可选中的灰色小字显示用时和最近一段模型输出。服务商只返回完整响应时，等待期间没有逐字预览。首次等待上限 60 秒，超时后可取消或选「延长至 120 秒并重试」。重试会重新发送同一请求和原先明确附加的照片，可能再次消耗额度。取消保留文字草稿。临时密钥需要重新输入，延长只对本次重试有效。
- **Agent 示例** 有提亮照片、蓝调夜景、逆光人像、黑白胶片、落日暖调和云层细节。打开雨街样片，点「蓝调夜景」，试试「稍微压低高光，让暮色的蓝更深，保留路灯的暖黄。」换成逆光人像时，试试「提亮脸上的阴影，保持肤色自然，保留发丝边缘的亮光。」
- **Agent → 接入 API Key · BYOK** 打开[服务商清单](../../docs/research/ios-byok.zh-CN.md)。选择密钥所属站点，填入普通 API 密钥，确认模型 ID 后点 **保存**。未配置时可先点示例打开接入页。接入后可以编辑草稿，首次发送时确认。使用套餐时请另选 **Agent 套餐 · 仅限交互使用**，核对[使用限制](../../docs/research/agent-plans.zh-CN.md)，填入对应套餐密钥。
- 进入 Agent 时仅核对设置和对应钥匙串条目是否存在，不尝试连接或取出密钥。模型尚未配置、密钥未保存时会提示。可手填模型 ID，也可点 **查找模型**，使用密钥查找模型时不发送照片数据。只使用有权使用的密钥，不要粘贴到对话或教程中。密钥按服务和端点保存在本机钥匙串。首次发送时显示接收端，文字模式发送意图、配方和照片摘要。主动附加预览并点发送时，才发送去元数据的 JPEG 缩略图。
- 在 **设置 → Agent 服务 → 允许附加照片预览** 中为当前端点和模型开启权限，默认关闭。点照片图标为本次消息附加预览，再点可移除。切换模型或端点后需重新开启。若开关不可用，可点「查找模型」核对图片输入能力，或继续使用文字摘要。
- **新增接入** 可搜索 Hugging Face、Vercel 或 OpenCode Console，三者均可直接查找公开模型。Hugging Face 支持推理令牌和公开应用设备码授权。设备码需注册 Client ID，切勿填入 Client Secret。[授权步骤](../../docs/guides/ai-providers-and-subscriptions.zh-CN.md)
- **手动输入的 API Key** 默认点「保存」后保留在本机钥匙串。重开设置时输入框留空即可沿用已保存的密钥。切换模型不会清除同一服务商、同一端点的密钥。
- **保持登录** 保存后下次打开可继续使用。Hugging Face 设备码登录请点 **检查授权并保存登录**。若服务提供刷新令牌和有效期，实际使用时会按需续期。面容 ID 只用于本机验证。一次性密钥不会保存。凭据被撤销或到期且无法续期时，需重新接入。
- 选择 OpenRouter 的目录端点，点 **通过 OpenRouter 授权** 后在浏览器里完成授权。将一次性授权码粘贴回弄影，点 **验证并保存**，将换取的密钥存入钥匙串。 [OpenRouter 授权指南](https://openrouter.ai/docs/guides/overview/auth/oauth)
- 点「基于此方案继续」可将当前方案附到下一条消息。可在「方案步骤」中检查启用的调整项。停止或重试时，对话会恢复草稿，并保留仍适用于当前修订的方案。重试沿用已有授权。如需再次发送照片预览，请重新附加。
- 请求被拒绝或服务商返回无效方案时，对话会说明原因，并按情况提供设置或重试入口。
- 导出使用已应用的配方。支持 JPEG、PNG、WebP 和 16 位 TIFF，可选 sRGB 或 Display P3。HEIC 和支持的 RAW 由 iOS 系统解码后交给 Rust 渲染。完整解码不可用时，部分 TIFF 容器的 RAW 和 Fujifilm RAF 可打开其中的 JPEG。App 会标明内嵌预览，导出限为最长边 1600 px 的 sRGB JPEG。项目会记录导入时所用的解码器。竖屏下，[内嵌预览的导出页](../../docs/guides/assets/studio/phone-embedded-zh-CN.jpg)会用原本设置格式的空间展示照片。轻点照片即可放大。横屏或使用辅助功能字号时，轻点缩略图放大。
- 从「文件」设置中依次选择格式、最长边、色域和画质，再向下滚动调整校验或另存 LUT。选择最长边后，顶部的像素尺寸立即更新。切换色域会清除旧文件体积。重新点 **查看文件大小** 核对。例见[佳能 RAW 的 Display P3 导出](../../docs/guides/assets/studio/phone-raw-p3-en.jpg)。界面预览仍为 sRGB。
- 有草稿时先对照两份构图和像素尺寸。轻点任一张图可[放大核对](../../docs/guides/assets/studio/phone-zoom-zh-CN.jpg)。双击或双指缩放，拖动查看细节。切换同构图的版本会保留放大的位置，构图变动时重新显示整张照片。查看预览不会应用草稿，也不会选择导出版本。
- 选 **应用草稿并继续**，会增加一个版本后再导出。选 **使用已保存版本**，会保留草稿并在底部标注 **不含草稿**。辅助功能字号下两个按钮简写为 **应用草稿** 和 **用已存版**，旁白读出完整动作。点 **重新选择版本** 可返回，已选格式和色域在这次导出里保留。导出前在摘要核对版本、预览和尺寸。预览按 sRGB 显示，实际色域取决于设置。
- 点 **导出 → 保存到照片**，按当前设置将已应用的版本存为新照片。例如，选择 JPEG、sRGB 和原尺寸，即可直接保存一张原尺寸 JPEG。首次保存按提示允许添加照片。若未授权，仍可导出文件。
- 也可以直接选 **存储到文件** 或 **分享**，无需照片权限。系统文件选择器确认存储后会显示文件名。取消选择位置后能重新打开，取消时不会显示成功提示。分享会先打开系统面板，可在里面选择去向。
- 需要控制体积时，点缩略图旁的 **查看文件大小**。弄影按所选设置生成临时成片，显示大小和精确字节数。设置和版本不变时，三个去向复用这份成片。点缩略图可放大核对已保存版本的 sRGB 预览。更换设置或关闭导出页会清理临时成片。渲染期间可点 **停止导出**，相册不接受当前格式时可改用文件或 JPEG。
- 空间有限时，**存储到文件** 简写为 **文件**。使用[大号辅助功能字体](../../docs/guides/assets/studio/phone-accessible-saved-zh-CN.jpg)时，点 **查看大小** 可核对体积。辅助功能标签保留完整名称。

**[密钥保护与升级](../../docs/guides/ai-providers-and-subscriptions.zh-CN.md)**。在设置中选择每次验证、5 分钟内有效或仅当前面容或指纹。旧密钥需重新保存后使用。也可以选择「仅本次使用」，发送确认时再输入。连接后点盾牌查看最近请求、锁定或删除密钥。

## 测试

`LumaSway` scheme 包含运行于 App 内的集成测试和 UI 测试。签名采用模拟器默认的本地签名，以便运行钥匙串用例。

```sh
xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
cargo test --locked --workspace
```

`testImportedPresetMaskAndCSPRoundTrip` 使用内置样片和现场生成的 XMP、CSP、PNG 蒙版核对预览、应用、反相、撤销、恢复、重做、缓存失效和文件完整性。`CaptureInfoTests` 核对对焦坐标与画布变换，有以下 RAW 样片时还会验证相机测光和对焦来源。

`LearnLookInputTests` 核对方向、缩放、隐私字段和取消后的临时文件清理。iOS 从系统可读图片中生成长边最多 1600 像素的 sRGB PNG，源文件最多 100 MB、1 亿像素。传入共享引擎的图片短边至少 24 像素，每张最多 4800 万像素、96 MiB。`testBeforeAfterProposalFitsRenderedPhotoAndSavesAfterApplying` 使用同一张演示图渲染的两个版本。`testTutorialSavesOnlySelectedAdjustmentsAtPreviewStrengthForManualEditing` 验证教程在 50% 强度下的选择、跨照片复用与手动微调。

基础测试使用随 App 分发的演示 JPEG 和 [合成 HEIC](../../fixtures/ios/orientation.heic)。可选用例在测试 App 的 `Documents/LumaSway QA` 中寻找下列输入。

- `proraw.dng` 使用清单锁定的 iPhone 12 Pro ProRAW 样片。还可加入 `olympus.orf` 验证 Olympus E-M10 Mark III。下载后核对 SHA-256。 [RAW 清单](../../fixtures/raw-corpus.json)
- `provider-url` 写入 `python3 scripts/test_ios_provider_stub.py` 启动时输出的 URL。回环替身检查 OpenAI 兼容的摘要与图片请求，以及 Anthropic 兼容的模型查询与摘要请求。Anthropic 用例也可用 `TEST_RUNNER_IOS_PROVIDER_CATALOG_STUB_URL` 传入 URL。 [替身脚本](../../scripts/test_ios_provider_stub.py)
- `RAW Corpus/` 可放入 `python3 scripts/fetch_raw_corpus.py --tier all` 下载并验证的文件。测试报告已放入的样片数量，逐一核对解码器、来源标记、原片哈希和重开结果。 [固定样片清单](../../fixtures/raw-corpus.json)
- `export-parity.json` 由同版本的主机 CLI 生成。运行 `cargo build --locked --release -p lumasway-cli`，再运行 `python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/export-parity.json` 并放入测试 App 容器。测试对比四种格式与两个色域的导出字节。

要单独重测 24 MP RAW，先放入固定清单里的 Canon CR3，使用 Release 配置并传入 `-only-testing:LumaSwayTests/EditorPerformanceTests ENABLE_TESTABILITY=YES`。测试记录导入到首帧、预览 p50/p95、全尺寸 TIFF16 耗时与测试进程峰值内存。

测量连续完整导入时，把固定 Canon CR3 和 Sony α7C II ARW 放入 `Documents/LumaSway QA/RAW Corpus`，设置 `TEST_RUNNER_IOS_QA_RAW_IMPORT_BENCHMARK=1`，运行 `testRepeatedRAWImportsKeepIndependentFrames`。两张照片各交替导入四次，下一次导入前移除上一个项目，并记录分段耗时、进程峰值 RSS 和预览哈希。

`testCanonWarmComparisonAndCommitPerformance` 在开启直方图的情况下测量反复切换修改前画面与方案预览的耗时，再连续保存多次编辑。测试记录对照画面和最后一次已保存预览的像素哈希。 [iOS 验证记录](../../docs/planning/ios-verification.md)

`testCanonOriginalBeforeAndResultPerformance` 在预热后开启直方图，循环切换原片、修改前和当前方案三张不同画面。测试记录请求到画面就绪的中位数与 p95，并验证缓存清理后仍能生成相同像素和直方图。 [三种画面对比实测](../../docs/planning/ios-verification.md#三种画面的连续对比--switching-between-three-comparison-frames)

`testLargeLUTComparisonAndSliderPerformance` 使用内置 JPEG 和现场生成的 65³ `.cube`，在 Release 配置记录 20 次预热后对比和 20 个不同滑块位置的耗时。用例核对像素及直方图，并检查替换或删除 LUT 后缓存失效。 [大型 LUT 实测](../../docs/planning/ios-verification.md#大型-lut-的对比与拖动--large-lut-comparison-and-scrubbing)

设置 `TEST_RUNNER_IOS_QA_SCRUB_PHASES=1` 并运行 `testManualScrubRenderPhasesPerformance`，用内置 JPEG 测量预热后的 32 次曝光变化，预览长边为 768 像素。测试分别记录配方准备、带直方图及不带直方图的渲染耗时，并输出最终像素和完整统计的哈希，供不同构建比对。

在未启用空间细节处理的情况下，共享渲染器在同一次像素遍历中完成线性调整与显示转换。 [单遍渲染验证](../../docs/planning/ios-verification.md#preview-pass-fusion)

`testCanonCurveHistogramPerformance` 使用同一份 2400 万像素 CR3，测量反复请求主曲线及红、绿、蓝三通道共用的输入直方图。测试单独记录首次计算耗时，并验证清理缓存后能重现相同分布。 [曲线直方图实测](../../docs/planning/ios-verification.md#曲线直方图复用--reusing-curve-histograms)

「文件」专项界面测试在模拟器的 **我的 iPhone** 位置使用两个新建空目录。分别将路径传给测试运行器的 `IOS_QA_EXPORT_FOLDER` 和 `IOS_QA_PROJECT_COPY_FOLDER`。JPEG 用例先用 `lumasway project create` 导入随包的 `rainy-street.jpg`，以原尺寸、sRGB 和画质 92 导出未经编辑的项目，再将成片的 SHA-256 传给 `IOS_QA_EXPORT_SHA256`。用例比对实际保存的文件，并在重启后复核。项目用例通过「文件」保存并重新打开已编辑的 `.photoproj`，检查原片、修订及后续编辑是否独立。 [文件验证记录](../../docs/planning/ios-verification.md)

`testLongHistoryKeepsTheFirstFrameAndPagesEveryRevision` 用内置 JPEG 和 6,500 条修订测量保存与重发已保存编辑的耗时，同时核对历史分页、保存后预览及原片。可编辑项目达到 512 条修订时，编辑器在后台准备请求索引。 [长历史性能实测](../../docs/planning/ios-verification.md#保存长历史项目--saving-projects-with-long-histories)

同一测试也测量已应用 Agent 方案的撤销和重做，核对跨越本次会话前的旧修订时的方案卡片，并覆盖其他项目句柄写入新编辑的情况。 [Agent 撤销和重做实测](../../docs/planning/ios-verification.md#长历史项目的-agent-撤销和重做--agent-undo-and-redo-with-long-histories)

测试还测量撤销或重做后保存新调整的耗时，核对保存前后的画面，并确认重发保存请求会返回原有修订。 [撤销或重做后保存实测](../../docs/planning/ios-verification.md#撤销或重做后保存新编辑--saving-edits-after-undo-or-redo)

`testOpeningRecentlyImportedCanonProject` 对比打开最新入库的 RAW 时有无保留解码会话的耗时，检查原片哈希、来源类型、编辑器首帧尺寸和像素一致性。 [iOS 验证记录](../../docs/planning/ios-verification.md)

复测大字号布局时，用 `xcrun simctl ui <device> content_size accessibility-extra-extra-extra-large` 设置模拟器字号，再设 `TEST_RUNNER_IOS_ACCESSIBILITY_WORKFLOW=1`。`testLibraryImportControlsAtAccessibilityTextSize` 和 `testChineseCameraReceiverAtAccessibilityTextSize` 检查项目库和相机入口。`EditorUITests` 中以 `AgentWorkflowAtAccessibilityTextSize` 结尾的两个用例使用英文和简体中文界面与屏幕键盘，验证发送和应用的触控范围、方案对比及手动调整保存。以 `LooksAndVersionChoiceAtAccessibilityTextSize` 结尾的两个用例检查风格库、分屏、版本选择与导出。保留上述开关，将字号改为 `extra-extra-extra-large`，运行 `testChineseExportPrioritizesPhotosAndKeepsFileActions` 和 `testExportCanOpenSaveToFilesAgainAfterCancellingThePicker`，检查常规字号最大一档的按钮换行。结束后恢复原字号。

设置 `TEST_RUNNER_IOS_ACCESSIBILITY_AUDIT=1` 并运行两个 `PrimaryScreensAccessibilityAudit` 用例。每种语言从项目库到导出各保留九屏截图和报告。文字裁切、缺少可读描述、点击区域及特征问题会让测试失败。动态字号和对比度提示需结合截图和大字号用例复核。详见[实测记录](../../docs/planning/studio-workspace-verification.md)。

复测 `testColdRecentRAWShowsSavedThumbnailAndCancels` 时，在专用模拟器中把带缩略图的大尺寸 RAW 项目放到最近项目首位，并把界面中的照片名称设为 `TEST_RUNNER_IOS_QA_COLD_RAW_PROJECT`。复测 `testRecentRAWFromNewerIOSShowsLocalizedDecoderGuidance` 时，把使用当前系统不支持的解码器的项目放到可见的其他最近项目中，再把名称设为 `TEST_RUNNER_IOS_QA_INCOMPATIBLE_RAW_PROJECT`。如果原片含有可读的内嵌 JPEG，另设 `TEST_RUNNER_IOS_QA_INCOMPATIBLE_HAS_PREVIEW=1`，检查新建预览项目、导出规格与原项目保留。

在模拟器「我的 iPhone」中放入校验有效、但当前系统无法解码原片的项目副本。把完整路径设为 `TEST_RUNNER_IOS_QA_UNDECODABLE_RAW_COPY`，运行 `testRestoreUndecodableRAWKeepsTheProjectWhenPreviewIsDeclined`。关闭新建预览提示后，从最近项目重开并检查原有 RAW 条目。

将清单中佳能 EOS R6 Mark II 的 6000 × 4000、版本 0 RAW 项目放在最近项目首位。把 `TEST_RUNNER_IOS_QA_RAW_EXPORT_FOLDER` 设为专用空目录的绝对路径，位置在模拟器的「我的 iPhone」。运行 `testRAWExportWritesTheChosenSizeAndDisplayP3Profile` 检查最长边、色域切换、文件体积与实际写入的 ICC 配置。

把尼康 Z f HE 样片的版本 1 内嵌预览项目 `FullRAWPreviewFixture.photoproj` 放在最近项目首位。设置 `TEST_RUNNER_IOS_QA_FULL_RAW_PROJECT=1` 后运行 `testEmbeddedPreviewOffersSeparateFullRAWProject`。检查新建完整 RAW 项目不会改写内嵌预览。再旋转预览草稿，导出时选已保存版本，放大检查并重新选择版本。

要验证重试界面，请在本机 11434 端口运行替身，设置 `TEST_RUNNER_PROVIDER_RECOVERY_UI=1`，并在专用模拟器运行 `LumaSwayUITests/ProviderRecoveryUITests`。此用例会设置自定义回环地址，并在每次发送前输入合成密钥。

`CameraImportTests` 以主动和被动 FTP 通过回环传输演示 JPEG 和固定 RAW 样片。`AgentQualityTests` 验证内置顾问处理 20 条中英文请求时的候选、渲染、提交及原片哈希。 [中英文用例](../../fixtures/ios/agent-quality-cases.json)

在专用模拟器上设置 `TEST_RUNNER_CAMERA_IMPORT_UI=1`，运行 `LumaSwayUITests/CameraTransferUITests`。测试从界面启动接收、发送 JPEG，确认只有勾选的文件生成项目。将 `TEST_RUNNER_CAMERA_IMPORT_ARW_PATH` 设为固定 Sony 样片的绝对路径，可同时覆盖 JPEG 与 RAW 双文件导入。模拟器测试默认使用回环地址。若主机允许接收该 Wi‑Fi 地址的连接，可设置 `TEST_RUNNER_CAMERA_IMPORT_LAN=1` 检查实际显示的地址。 设置 `TEST_RUNNER_CAMERA_IMPORT_ACTIVE_UI=1`，可使用主动 FTP 复测完整文件的接收流程。 批量停止用例还需要把固定的 Canon CR3 放在 Sony ARW 旁。复测 Sony 导入性能时，把清单中的两张 Sony 样片放入测试 App 的 RAW 样本目录，以 Release 配置和 `ENABLE_TESTABILITY=YES` 运行 `CameraImportTests/testSonyCameraImportPerformance`。输出分别记录 FTP 确认、收到选片项、后台准备、确认入库和首个可编辑帧的耗时。

要测试真机的 Wi‑Fi 接收，将 Mac 和 iPhone 连到同一 Wi‑Fi，让 iPhone 与 Xcode 配对，并在测试 App 的 RAW 样片目录放入固定的 Sony α7C II ARW。用 `uuidgen` 生成测试编号，再用 `--device`、`--ticket` 和 `--raw` 参数启动 Mac 发送脚本。用相同编号设置 `TEST_RUNNER_CAMERA_LAN_TICKET`，在 iPhone 上运行 `LumaSwayTests/CameraImportTests/testPhysicalWiFiReceiverWithExternalSender`。Xcode 设备连接用于读取会话，照片通过 Wi‑Fi 传输。加上 `--active` 可测试 `PORT` 和 `EPRT`。 [Mac 发送脚本](../../scripts/test_ios_camera_lan.py)

如果需要通过真机 Wi‑Fi 接收端准备完整 RAW 样片，在同一原生 XCTest 中加设 `TEST_RUNNER_CAMERA_LAN_STAGE_RAW_CORPUS=1`，Mac 发送脚本使用 `--raw-corpus` 指向样片目录。测试核对文件名及 SHA-256 后写入 iPhone 的 `Documents/LumaSway QA/RAW Corpus`。

## Agent 服务商评测与摄影复核

[Agent 控件用法](../../docs/guides/ai-providers-and-subscriptions.zh-CN.md) · [实测记录](../../docs/planning/ios-verification.md#agent-control-coverage)

启动 `python3 scripts/test_ios_provider_stub.py`，将返回地址设为 `TEST_RUNNER_AGENT_QA_STUB_URL`，运行 `AgentQualityTests/testEveryApplicableAgentControl`。若要覆盖完整 RAW，将固定样片 `arw-sony-a7c2-aps-c.arw` 放在专用模拟器 App 的 `Documents/LumaSway QA/` 下，设置 `TEST_RUNNER_AGENT_QA_RAW=1`。用例通过实际提示词和回环替身核对目录、半强度渲染、提交、导出和撤销重做。

在专用模拟器的 Agent 设置中选择服务商预设，将密钥保存在 App 中。沿用预设端点，选一个明确支持文字对话的模型。设置 `TEST_RUNNER_AGENT_QA_PREFLIGHT=1` 后运行 `AgentQualityTests/testProviderQualityReadiness`，可在本地检查四个预设的钥匙串记录。该检查只报告是否配置密钥，不向服务商发送请求。

将 `TEST_RUNNER_AGENT_QA_PROFILE` 设为 `glm`、`deepseek`、`minimax` 或 `kimi`，将 `TEST_RUNNER_AGENT_QA_MODEL` 设为具体模型 ID，运行 `AgentQualityTests/testBilingualProviderQualityCases`。Release 配置传入 `ENABLE_TESTABILITY=YES`。测试使用随 App 提供的同一张演示照片，经逐次授权流程发送 20 条摘要请求。要在本地演练，启动 `scripts/test_ios_provider_stub.py`，将服务商选为 `ollama`，并把替身输出的回环 URL 写入 `TEST_RUNNER_AGENT_QA_STUB_URL`。

在模拟器上评测本机真实模型时，将 `TEST_RUNNER_AGENT_QA_PROFILE` 设为 `lmstudio`，将 `TEST_RUNNER_AGENT_QA_LOCAL_URL` 设为本机 OpenAI 兼容的回环端点，并设置 `TEST_RUNNER_AGENT_QA_MODEL`。同一组 20 条用例会生成标记为本机推理的报告。用已记录的回复对比引擎行为时，设置 `TEST_RUNNER_AGENT_QA_REPLAY=1`。连接真实本机模型运行 `AgentQualityTests/testLocalInferenceStopAndRetry`，可验证停止后保留草稿、手动编辑仍能保存，以及重新授权后从新修订重试。

要验收附图，连接支持图片的本机模型，沿用回环端点及模型变量，并设置 `TEST_RUNNER_AGENT_QA_LOCAL_VISION=1` 后运行 `AgentQualityTests/testBilingualLocalVisionWithApprovedPreview`。两条中英文黑白用例分别检查撤销授权后无请求、同意后只附一次预览，以及应用方案后演示原片保持一致。 [本地视觉模型验收](../../docs/planning/ios-verification.md#本地视觉模型与附图授权--local-vision-and-photo-approval)

测试日志中的 `AGENT QUALITY REVIEW` 会打印运行 ID。用模拟器 App 数据容器下 `Documents/LumaSway QA/Agent Reviews` 中对应的目录执行 `python3 scripts/package_ios_agent_review.py --run <运行目录> --out <新输出目录>`。对照 `index.html`，在 `photography-review.csv` 把每一条记为 `pass` 或 `fail`。评完后可带 `--review <已填写的CSV>` 重新打包到新目录。正式验收要求每个真实服务商机械校验 20/20，20 条全部完成摄影复核且至少 18 条确认方向正确。本地替身报告只用于流程验收。

编译、样片、替身与实际设备验证分别记录在 [iOS 验证记录](../../docs/planning/ios-verification.md)。

其他已支持店面使用已保存的密钥首次确认并发送成功后，Agent 会记住当前接收方、模型与预览权限的授权。如果 AI 服务运行在局域网中的另一台设备上，请选择自定义服务商，填写 iPhone 信任的 HTTPS 地址，并在 iOS 提示时允许访问本地网络。设置内可查看内置隐私政策。商店文案、截图流程及中国大陆和阿里云材料见 [App Store 上架准备](Release/README.zh-CN.md)。
