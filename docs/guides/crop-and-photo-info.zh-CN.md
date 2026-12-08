# macOS 裁剪、二次构图与照片信息

[English](crop-and-photo-info.md) · [返回弄影](../../README.zh-CN.md)

打开照片，点画布下方的 **裁剪**。选定比例后，拖动框内移动取景位置，拖四角改变大小，触控板捏合可围绕手指所在位置缩放。选「自由」可独立调节宽高。「切换横竖幅」只改变裁框形状，左转或右转 90° 会转动照片并带着裁框一起转。点「重置裁框」可重新取全幅。回车完成，Esc 取消。旋转和裁剪共同写入一条项目修订，重开裁剪时仍能取回框外内容。交互参考了手机相册中的比例预设、角点拖动和完成按钮。[Apple 照片](https://support.apple.com/guide/iphone/iph0f3ebb1dd/ios) · [Google 相册](https://support.google.com/photos/answer/6128850?co=GENIE.Platform%3DAndroid&hl=zh-Hans)

## 不同画幅，主体放在哪里

下表以最终裁框的左上角为原点，横向和纵向各自从 0% 量到 100%。相同比例可以有多种构图。先确定想留下的主体、背景和视线方向，再选辅助线。

| 宽高比 | 可以从这里开始 | 可尝试的取景点或线 |
| --- | --- | --- |
| 3:2 | 4×6 英寸冲印、人文、街头 | 行人朝右走，可将人放在左侧三分交点，右边留出街道。想让主体更靠中间时，横向移到 38.2%。 |
| 4:3 | 手机日常、人与环境 | 把主体靠近一个三分交点，对侧留下一个有意义的环境元素。居中拍摄建筑时，让垂直中线穿过建筑轴线。 |
| 1:1 | 头像、静物、商品 | 用中心十字对准主体；拍对称物件时，同时比较左右留白。 |
| 16:9、2:1 | 桌面壁纸、横屏封面、风景 | 天空精彩时，地平线靠下三分线；前景精彩时，靠上三分线。拍水面倒影可以用水平中线。 |
| 9:16、4:5、2:3、3:4 | 竖屏封面、锁屏、人像 | 眼睛靠近上三分线。人物看向左侧时，可试右上三分点，让视线前方有空间。 |

表中的组合是拍摄起点。富士介绍画幅对画面平衡的影响，以及正方形的对称性；尼康用地平线、倒影和运动方向说明怎样分配留白；Adobe 建议用上三分线安排人像眼位。[富士画幅指南](https://www.fujifilm-x.com/en-gb/learning-centre/working-with-different-aspect-ratios/) · [富士正方形构图](https://www.fujifilm-x.com/en-gb/learning-centre/shoot-square/) · [尼康构图指南](https://www.nikonusa.com/learn-and-explore/c/tips-and-techniques/5-easy-composition-guidelines) · [Adobe 人像取景](https://www.adobe.com/express/learn/blog/how-to-take-portrait-photos-with-your-phone)

## 虚线和交点怎么读

- **中心、三分、黄金分割**分别在每条轴的 50%、33.3% / 66.7%、38.2% / 61.8% 处画线。横竖线的交点标成小圆点。改变画幅后，相对坐标相同，点之间的像素距离随之改变。[富士黄金分割](https://www.fujifilm-x.com/en-gb/learning-centre/the-golden-ratio/)
- **黄金三角**连接一组对角，从另两个角向主对角线作垂线，两个垂足就是取景点。以左上到右下的主线为例，3:2 的垂足约在 (30.8%, 30.8%) 和 (69.2%, 69.2%)；4:3 为 36% 和 64%；16:9 为 24.0% 和 76.0%；正方形的两个点重合在中心。构图菜单也有反方向的主线，适合沿不同走向的街道、栏杆取景。[摄影教材中的几何定义](https://cbseacademic.nic.in/web_material/Curriculum24/publication/Photography_Module2.pdf#page=80) · [尼康三角构图示例](https://www.nikon.co.uk/en_GB/learn-and-explore/magazine/tips-and-tricks/7-composition-grids-to-try-for-better-food-photography)
- **随画幅推荐**在方幅显示中心十字，在其他画幅显示三分网格。可以随时切换或隐藏辅助线。导出只包含选中的画面。

## 读取与编辑 EXIF

点画布顶部的 **ⓘ 照片信息 · EXIF**。展开「原片标签」可查看系统读取的原始标签。表单支持作者、版权、说明、拍摄时间、相机厂商和型号、镜头、ISO、曝光时间、光圈及焦距。曝光时间可填 `1/125` 或 `0.008`，拍摄时间格式为 `2024:02:29 12:34:56`。

点「保存」后，列出的非空字段随项目修订保存，写入此后的 JPEG、PNG、16 位 TIFF 和 WebP 导出。留空可省略单个字段，「清除导出信息」可恢复默认的无 EXIF 导出。原片内容保留，GPS 和厂商私有标签不随导出复制。

将 `lumasway inspect --project scene.photoproj --include-exif --json` 用于读取原片标签和已有的可编辑字段。读取须显式开启，输出可包含原片的 GPS 坐标。命令行支持 JPEG、PNG、TIFF、WebP、HEIF/AVIF 和部分基于 TIFF 的 RAW。macOS ImageIO 可能额外支持其他格式和标签。

把下面的操作放入同一份 EditPlan，执行 `lumasway recipe apply --project scene.photoproj --plan crop.json --json`。资源 ID 和版本从 `inspect` 读取。坐标以顺时针旋转后画面的左上角为原点，使用归一化数值。

```json
[
  {"op":"set","id":"geometry.rotate90","value":90},
  {"op":"set","id":"geometry.crop","value":{"x":0.25,"y":0.25,"width":0.5,"height":0.5}}
]
```

构图线、比例按钮和手势属于 Mac 界面。CLI 直接接受最终裁剪矩形。

CLI 可用同一条操作。例如，`{"op":"set","id":"metadata.exif","value":{"artist":"弄影","iso":"400","exposureTime":"1/125"}}` 替换本次导出的字段集合；`{"op":"reset","id":"metadata.exif"}` 清除该集合。
