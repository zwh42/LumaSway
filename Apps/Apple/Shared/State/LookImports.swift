import CryptoKit
import Foundation

enum LookFile: CaseIterable, Identifiable, Sendable {
    case preset, lut, mask
    var id: Self { self }

    var extensions: [String] {
        switch self {
        case .preset: ["xmp", "acv", "pp3", "dcp", "rrpreset"]
        case .lut: ["cube", "3dl", "csp", "png"]
        case .mask: ["png", "tiff", "tif"]
        }
    }
    #if os(macOS)
    var symbol: String {
        switch self {
        case .preset: "camera.filters"
        case .lut: AdjustmentIcon.symbol(for: "look.lut")
        case .mask: AdjustmentIcon.symbol(for: "look.mask")
        }
    }
    #endif
    func title(_ zh: Bool) -> String {
        switch self {
        case .preset: zh ? "预设" : "Preset"
        case .lut: "LUT"
        case .mask: zh ? "蒙版" : "Mask"
        }
    }
    func help(_ zh: Bool) -> String {
        switch self {
        case .preset:
            zh ? "可多选 XMP、ACV、PP3、RapidRAW (.rrpreset) 或 DCP 影调曲线。"
               : "Select one or more XMP, ACV, PP3, RapidRAW (.rrpreset) or DCP tone curve files."
        case .lut:
            zh ? "导入显示域 LUT，支持 CUBE、3DL、CSP 和 Hald CLUT PNG。"
               : "Import a display LUT in CUBE, 3DL, CSP or Hald CLUT PNG format."
        case .mask:
            zh ? "导入与未裁剪原片同宽高比的灰度 PNG 或 TIFF。白色应用全部调色，黑色保留原片。"
               : "Import a grayscale PNG or TIFF matching the uncropped photo’s aspect ratio. White applies all edits. Black preserves the original."
        }
    }
}

enum ImportedLook: Sendable {
    case preset(ImportedPreset)
    case lut(LutRecord)
    case mask(MaskRecord)

    static func read(_ kind: LookFile, at url: URL, session: RustSession) throws -> Self {
        switch kind {
        case .preset: .preset(try session.importPreset(at: url))
        case .lut: .lut(try session.importLut(cubeURL: url))
        case .mask: .mask(try session.importMask(at: url))
        }
    }
}

/// Persist converted controls, never the source sidecar, file path or embedded payloads.
/// Separate files let an unreadable entry fail independently of all other imports.
struct LocalPreset: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let adjustments: ImportedPreset

    init(name: String, format: String, recipe: EditRecipe, operations: [EditOperationPayload]) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let frozen = try RustSession.presetOperations(recipe: recipe, operations: operations)
        guard !trimmed.isEmpty, !frozen.isEmpty else {
            throw BridgeError.rustError("需要名称和可保存的调色参数 / Enter a name and select color edits.")
        }
        try self.init(name: String(trimmed.prefix(80)), adjustments: ImportedPreset(
            alternate: nil, format: format, operations: frozen, skipped: [], warnings: []
        ))
    }

    init(name: String, adjustments: ImportedPreset) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let digest = SHA256.hash(data: try encoder.encode(adjustments) + Data(name.utf8))
        id = "local-" + digest.map { String(format: "%02x", $0) }.joined()
        self.name = name
        self.adjustments = adjustments
    }

    func preset(for project: ProjectInspect, controls: [ControlSpec]) -> SmartPreset? {
        let alternate = adjustments.alternate.flatMap { $0.raw == project.isRaw ? $0 : nil }
        var skipped = alternate?.skipped ?? adjustments.skipped
        let usable = (alternate?.operations ?? adjustments.operations).filter { op in
            guard let spec = controls.first(where: { $0.id == op.controlId }),
                  spec.applicability != (project.isRaw ? "rasterOnly" : "rawOnly") else {
                skipped.append(op.controlId)
                return false
            }
            return true
        }
        guard !usable.isEmpty else { return nil }
        let format = adjustments.format.uppercased()
        let extra = skipped.joined(separator: ", ")
        let origin = [
            "pair": ("修前修后", "Before & After"), "match": ("参考图对色", "Match reference"),
            "tutorial": ("文字教程", "Tutorial"), "agent": ("Agent", "Agent")
        ][adjustments.format]
        let dcp = adjustments.format == "dcp"
        let en = dcp ? "Only the DCP tone curve replaces the master curve. Camera matrices and look tables are skipped."
            : origin.map { "\($0.1) · \(usable.count) editable adjustments" } ?? "\(format) · \(usable.count) edits. Rendering may differ from the source app."
        let zh = dcp ? "仅用 DCP 影调曲线替换主曲线，跳过相机矩阵和颜色查找表。"
            : origin.map { "\($0.0) · \(usable.count) 项可调参数" } ?? "\(format) · 已转换 \(usable.count) 项调整，效果可能与原软件有差异。"
        let credit = adjustments.creator.map { " · " + $0 } ?? ""
        let description = LocalizedText(
            en: en + credit
                + (extra.isEmpty ? "" : "\nSkipped \(extra)"),
            zhCn: zh + credit
                + (extra.isEmpty ? "" : "\n已跳过 \(extra)")
        )
        return SmartPreset(id: id, category: "imported", name: .init(en: name, zhCn: name),
                           description: description, tags: [format, adjustments.creator].compactMap { $0 }, guidance: "", pitfalls: "",
                           sources: [], operations: usable)
    }
}

struct LocalPresetLibrary {
    let directory: URL
    private(set) var items: [LocalPreset]

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "LumaSway/Presets")) {
        self.directory = directory
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        items = files.compactMap { file -> LocalPreset? in
            guard file.pathExtension == "json", file.lastPathComponent.hasPrefix("local-"),
                  let data = try? Data(contentsOf: file),
                  let item = try? JSONDecoder().decode(LocalPreset.self, from: data),
                  file.lastPathComponent == item.id + ".json" else { return nil }
            return item
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    mutating func save(_ item: LocalPreset) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(item).write(to: directory.appending(path: item.id + ".json"), options: .atomic)
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
    }

    mutating func remove(id: String) throws {
        guard let item = items.first(where: { $0.id == id }) else { return }
        try FileManager.default.removeItem(at: directory.appending(path: item.id + ".json"))
        items.removeAll { $0.id == id }
    }
}

/// Batch imports never apply an arbitrary last file. Hold only converted
/// settings, release each security scope before opening the next file.
struct PresetBatch: Sendable {
    var items: [LocalPreset] = []
    var failures: [String] = []

    static func read(_ urls: [URL], session: RustSession) async -> Self {
        await Task.detached(priority: .userInitiated) {
            var batch = Self()
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let preset = try session.importPreset(at: url)
                    batch.items.append(try LocalPreset(name: url.deletingPathExtension().lastPathComponent,
                                                       adjustments: preset))
                } catch {
                    batch.failures.append(url.lastPathComponent)
                }
            }
            return batch
        }.value
    }

    func save(to library: inout LocalPresetLibrary, language: AppLanguage) -> String {
        var saved = Set<String>()
        var failed = failures
        for item in items {
            do { try library.save(item); saved.insert(item.id) }
            catch { failed.append(item.name) }
        }
        let zh = language == .zhCN
        let status = zh ? "已存入 \(saved.count) 套风格，照片未改动。" :
            "Saved \(saved.count) looks. Photo unchanged."
        guard !failed.isEmpty else { return status }
        let detail = failed.prefix(4).joined(separator: ", ")
        return status + (zh ? "\n未导入 \(failed.count) 个文件 · \(detail)" :
            "\nSkipped \(failed.count) files · \(detail)")
    }
}
