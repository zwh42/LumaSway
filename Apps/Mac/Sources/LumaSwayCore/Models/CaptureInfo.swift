import CoreGraphics
import Foundation

struct CaptureRow: Identifiable, Equatable, Sendable {
    let title: String
    let value: String
    var id: String { title }
}

extension IngestPhotoMetadata {
    /// Shared presentation for all Apple viewers. Keep raw codes in the underlying metadata.
    /// The allowlist deliberately excludes identifiers, free-form text, paths and location.
    func captureRows(_ language: AppLanguage) -> [CaptureRow] {
        func t(_ cn: String, _ en: String) -> String { language == .zhCN ? cn : en }
        var rows: [CaptureRow] = []
        func add(_ title: String, _ value: String?) {
            if let value, !value.isEmpty { rows.append(.init(title: title, value: value)) }
        }
        func code(_ key: Int?, _ values: [Int: String]) -> String? {
            key.map { values[$0] ?? "EXIF \($0)" }
        }
        func equipment(_ make: String?, _ model: String?) -> String? {
            guard let make, let model else { return model ?? make }
            return model.lowercased().hasPrefix(make.lowercased()) ? model : "\(make) \(model)"
        }
        func location(_ point: CGPoint) -> String {
            String(format: "X %.1f%% · Y %.1f%%", point.x * 100, point.y * 100)
        }

        add(t("光圈", "Aperture"), fNumber.map { String(format: "f/%.3g", $0) })
        add(t("快门", "Shutter"), exposureTime)
        add("ISO", iso.map(String.init))
        add(t("焦距", "Focal length"), focalLengthMm.map { String(format: "%.5g mm", $0) })
        if let f = focalLength35mm, f > 0 { add(t("等效焦距", "35 mm equiv."), "\(f) mm") }
        if let ev = exposureBiasEv {
            add(t("曝光补偿", "Compensation"), ev == 0 ? "0 EV" : String(format: "%+.2g EV", ev))
        }
        let unknown = t("未知", "Unknown"), other = t("其他", "Other")
        let auto = t("自动", "Auto"), manual = t("手动", "Manual")
        let average = t("平均", "Average"), matrix = t("多区", "Multi-segment")
        let center = t("中央重点平均", "Center-weighted average")
        add(t("测光", "Metering"), code(meteringMode, [
            0: unknown, 1: average, 2: center, 3: t("点测光", "Spot"),
            4: t("多点测光", "Multi-spot"), 5: matrix, 6: t("局部测光", "Partial"), 255: other
        ]))
        if let sony = sonyMeteringMode {
            let mode = [0x100: matrix, 0x200: center, 0x301: t("标准点测光", "Standard spot"),
                        0x302: t("大点测光", "Large spot"), 0x400: average, 0x500: t("高光重点", "Highlight-weighted")]
            add(t("索尼测光", "Sony metering"), mode[sony] ?? String(format: "0x%04X", sony))
        }
        add(t("对焦模式", "Focus mode"), focusMode)
        add(t("相机对焦点", "Camera AF"), cameraFocusPoint.map(location))
        if let source = focusPointSource {
            let sources = ["sony-focus-location": "Sony FocusLocation", "nikon-af-info-2": "Nikon AFInfo2",
                           "fujifilm-focus-pixel": "Fujifilm FocusPixel"]
            add(t("对焦点来源", "AF source"), sources[source] ?? source)
        }
        if let size = focusFrameSize, size.count == 2 {
            add(t("对焦参考尺寸", "AF reference"), "\(size[0]) × \(size[1]) px")
        }
        if let point = Self.normalizedPoint(subjectPointNorm) {
            add(t("EXIF 主体中心", "EXIF subject"), location(point))
        }
        if let area = subjectArea, area.count == 3 || area.count == 4 {
            add(t("主体区域", "Subject area"), area.count == 3 ? "Ø \(area[2]) px" : "\(area[2]) × \(area[3]) px")
        }
        if let distance = subjectDistanceM, distance > 0 {
            add(t("主体距离", "Subject distance"), String(format: "%.4g m", distance))
        }
        add(t("曝光程序", "Program"), code(exposureProgram, [
            0: unknown, 1: manual, 2: t("程序自动", "Program AE"), 3: t("光圈优先", "Aperture priority"),
            4: t("快门优先", "Shutter priority"), 5: t("创意", "Creative"), 6: t("运动", "Action"),
            7: t("人像", "Portrait"), 8: t("风景", "Landscape")
        ]))
        add(t("曝光模式", "Exposure mode"), code(exposureMode, [0: auto, 1: manual, 2: t("自动包围", "Auto bracket")]))
        add(t("白平衡", "White balance"), code(whiteBalance, [0: auto, 1: manual]))
        add(t("光源", "Light source"), code(lightSource, [
            0: unknown, 1: t("日光", "Daylight"), 2: t("荧光灯", "Fluorescent"), 3: t("钨丝灯", "Tungsten"),
            4: t("闪光灯", "Flash"), 9: t("晴天", "Fine weather"), 10: t("阴天", "Cloudy"), 11: t("阴影", "Shade"),
            12: t("日光色荧光灯", "Daylight fluorescent"), 13: t("昼白色荧光灯", "Day white fluorescent"),
            14: t("冷白色荧光灯", "Cool white fluorescent"), 15: t("白色荧光灯", "White fluorescent"),
            16: t("暖白色荧光灯", "Warm white fluorescent"), 17: "A", 18: "B", 19: "C", 20: "D55",
            21: "D65", 22: "D75", 23: "D50", 24: t("摄影棚钨丝灯", "Studio tungsten"), 255: other
        ]))
        if let flash {
            let mode = [1: t("强制开启", "On"), 2: t("关闭", "Off"), 3: auto][(flash >> 3) & 3]
            let fired = flash & 1 == 1 ? t("已闪光", "Fired") : t("未闪光", "Did not fire")
            let redEye = flash & 64 != 0 ? t("防红眼", "Red-eye reduction") : nil
            add(t("闪光灯", "Flash"), flash & 32 != 0 ? t("无闪光功能", "No flash function") :
                [mode, fired, redEye].compactMap { $0 }.joined(separator: " · "))
        }
        add(t("机身", "Camera"), equipment(cameraMake, cameraModel))
        add(t("镜头", "Lens"), equipment(lensMake, lensModel))
        if let zoom = digitalZoomRatio, zoom > 0 {
            add(t("数码变焦", "Digital zoom"), String(format: "%.3g×", zoom))
        }
        if let date = captureTimeIso {
            let label = switch timeSource {
            case "exif-original": t("拍摄时间", "Captured")
            case "exif-digitized": t("数字化时间", "Digitized")
            case "file-mtime": t("文件修改时间", "File modified")
            default: t("EXIF 时间", "EXIF time")
            }
            let zone = timeSource == "file-mtime" ? " UTC" : offsetTime.map { " \($0)" } ?? ""
            add(label, date.replacingOccurrences(of: "T", with: " ") + zone)
        }
        if let releaseMode {
            let mode = switch releaseMode {
            case .normal: t("普通", "Normal")
            case .continuous: t("连拍", "Continuous")
            case .exposureBracketing: t("包围曝光", "Exposure bracketing")
            case .wbBracketing: t("白平衡包围", "WB bracketing")
            case .droBracketing: t("动态范围包围", "DRO bracketing")
            case .other: other
            }
            add(t("驱动模式", "Drive mode"), mode)
        }
        if let number = burstSequenceNumber, number > 0 { add(t("连拍序号", "Burst frame"), "#\(number)") }
        if let width, let height { add(t("原始尺寸", "Dimensions"), "\(width) × \(height) px") }
        add(t("EXIF 方向", "Orientation"), code(orientation.map(Int.init), [
            1: t("正常", "Normal"), 2: t("水平镜像", "Mirror horizontal"), 3: "180°", 4: t("垂直镜像", "Mirror vertical"),
            5: t("转置", "Transpose"), 6: t("顺时针 90°", "90° CW"), 7: t("反转置", "Transverse"), 8: t("逆时针 90°", "90° CCW")
        ]))
        add(t("EXIF 色彩空间", "EXIF color"), code(colorSpace, [1: "sRGB", 2: "Adobe RGB", 65535: t("未校准", "Uncalibrated")]))
        add(t("场景模式", "Scene mode"), code(sceneCaptureType, [
            0: t("标准", "Standard"), 1: t("风景", "Landscape"), 2: t("人像", "Portrait"), 3: t("夜景", "Night")
        ]))
        add(t("传感器", "Sensor"), code(sensingMethod, [
            1: unknown, 2: t("单片彩色", "One-chip color"), 3: t("双片彩色", "Two-chip color"),
            4: t("三片彩色", "Three-chip color"), 5: t("彩色顺序面阵", "Color sequential area"),
            7: t("三线阵", "Trilinear"), 8: t("彩色顺序线阵", "Color sequential linear")
        ]))
        return rows
    }
}

extension ProjectInspect {
    /// Match the FFI's working pyramid. Integer rounding in a tight crop depends
    /// on which layer the renderer used, including both steps for a scrub frame.
    func previewSourceSize(scrub: Bool = false) -> CGSize {
        var size = CGSize(width: Int(width), height: Int(height))
        for edge: CGFloat in scrub ? [1600, 768] : [1600] {
            let longest = max(size.width, size.height)
            if longest > edge {
                let scale = edge / longest
                size = CGSize(width: max(1, (size.width * scale).rounded()),
                              height: max(1, (size.height * scale).rounded()))
            }
        }
        return size
    }
}

extension EditRecipe {
    /// Mirror the Rust renderer's Stage D on an already EXIF-oriented point. Use
    /// the pre-edit pixel dimensions for the rotation and the inscribed zoom.
    func projectedFocusPoint(_ point: CGPoint, sourceSize: CGSize) -> CGPoint? {
        guard (0...1).contains(point.x), (0...1).contains(point.y),
              sourceSize.width >= 1, sourceSize.height >= 1 else { return nil }
        var x = point.x, y = point.y
        var w = sourceSize.width, h = sourceSize.height
        if let lens, lens.horizontal != 0 || lens.vertical != 0 || lens.distortion != 0 {
            guard let mapped = lens.project(point, size: sourceSize) else { return nil }
            x = mapped.x
            y = mapped.y
        }
        switch geometryRotate90 % 360 {
        case 90: (x, y) = (1 - y, x); swap(&w, &h)
        case 180: (x, y) = (1 - x, 1 - y)
        case 270: (x, y) = (y, 1 - x); swap(&w, &h)
        default: break
        }
        if geometryFlipH { x = 1 - x }
        if geometryFlipV { y = 1 - y }
        if abs(geometryStraighten) > 1e-3 {
            let radians = geometryStraighten * .pi / 180
            let s = sin(radians), c = cos(radians)
            let zoom = max(1, abs(c) + abs(s) * max(h / w, w / h))
            let dx = (x - 0.5) * w, dy = (y - 0.5) * h
            x = 0.5 + zoom * (dx * c - dy * s) / w
            y = 0.5 + zoom * (dx * s + dy * c) / h
        }
        let crop = geometryCrop
        guard crop.width > 0, crop.height > 0 else { return nil }
        let left = min(w - 1, floor(crop.x * w)), top = min(h - 1, floor(crop.y * h))
        x = (x * w - left) / min(w - left, max(1, (crop.width * w).rounded()))
        y = (y * h - top) / min(h - top, max(1, (crop.height * h).rounded()))
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        if let frame, frame.style != 0 {
            let layout = frame.layout(CGSize(width: min(w - left, max(1, (crop.width * w).rounded())),
                                             height: min(h - top, max(1, (crop.height * h).rounded()))))
            x = (layout.photo.minX + x * layout.photo.width) / layout.canvas.width
            y = (layout.photo.minY + y * layout.photo.height) / layout.canvas.height
        }
        return CGPoint(x: x, y: y)
    }
}

extension LensCorrections {
    /// Invert the Rust source lookup for overlays. The radial map is monotonic
    /// for the contract's distortion range, so bisection needs no root choice.
    fileprivate func project(_ point: CGPoint, size: CGSize) -> CGPoint? {
        let w = size.width, h = size.height
        let cx = (w - 1) * 0.5, cy = (h - 1) * 0.5
        let u = (point.x - 0.5) * w, v = (point.y - 0.5) * h
        let k = -distortion * 0.0025
        let px = horizontal * 0.003, py = vertical * 0.003
        let radius = sqrt((u * u + v * v) / max(0.25, cx * cx + cy * cy))
        let target = radius * (1 + max(k, 0))
        guard target <= 1 + k + 1e-9 else { return nil }
        var lo = 0.0, hi = 1.0
        for _ in 0..<32 {
            let r = (lo + hi) * 0.5
            if r * (1 + k * r * r) < target { lo = r } else { hi = r }
        }
        let inverse = (1 + max(k, 0)) / (1 + k * hi * hi)
        let tilt = px * u / max(0.5, cx) + py * v / max(0.5, cy)
        let denominator = 1 - inverse * tilt
        guard denominator > 0 else { return nil }
        let scale = inverse * (1 + abs(px) + abs(py)) / denominator
        let result = CGPoint(x: 0.5 + u * scale / w, y: 0.5 + v * scale / h)
        guard (0...1).contains(result.x), (0...1).contains(result.y) else { return nil }
        return result
    }
}
