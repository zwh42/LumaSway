import SwiftUI

enum ToolSpecialty: String {
    case geometry, grading, lut, mask, local, frame, point, analysis
}

struct StudioTool: Identifiable {
    let id: String
    let title: String
    let alternateTitle: String?
    let symbol: String
    let group: String
    let basic: Bool
    let specialty: ToolSpecialty?

    @MainActor static func available(in model: EditorModel, language: AppLanguage, basicLabels: Bool = false) -> [Self] {
        var tools = [
            Self(id: "analysis", title: language.text("Analysis & match", "评片与对色"), alternateTitle: language.text("Scopes", "示波器"), symbol: "waveform.path.ecg", group: "color", basic: true, specialty: .analysis),
            Self(id: "local", title: language.text("Local layers", "局部图层"), alternateTitle: language.text("Masks", "局部蒙版"), symbol: "square.3.layers.3d", group: "color", basic: false, specialty: .local),
            Self(id: "frame", title: language.text("Frame", "相框"), alternateTitle: nil, symbol: "rectangle.inset.filled", group: "geometry", basic: true, specialty: .frame),
            Self(id: "point", title: language.text("Point color", "点颜色"), alternateTitle: nil, symbol: "eyedropper", group: "color", basic: false, specialty: .point),
            Self(id: "geometry", title: language.text("Crop & rotate", "裁切与旋转"), alternateTitle: nil, symbol: "crop.rotate",
                 group: "geometry", basic: true, specialty: .geometry),
            Self(id: "grading", title: language.text("Color wheels", "分区色轮"), alternateTitle: nil, symbol: "circle.hexagongrid",
                 group: "grading", basic: false, specialty: .grading),
            Self(id: "lut", title: language.text("Custom LUT", "自定义 LUT"), alternateTitle: nil, symbol: "cube",
                 group: "color", basic: false, specialty: .lut),
            Self(id: "mask", title: language.text("Grayscale mask", "灰度蒙版"), alternateTitle: nil,
                 symbol: "circle.lefthalf.filled", group: "color", basic: false, specialty: .mask)
        ]
        for control in model.schema.controls where model.isApplicable(control) {
            if control.id == CurveChannel.master.controlId {
                tools.append(Self(id: control.id, title: language.text("Curves", "曲线"), alternateTitle: control.label.text(for: language),
                                  symbol: "point.topleft.down.to.point.bottomright.curvepath",
                                  group: "light", basic: false, specialty: nil))
                continue
            }
            guard control.kind == "number", !["local.", "point.", "frame."].contains(where: control.id.hasPrefix) else { continue }
            let label = basicLabels ? control.plainLabel : control.label
            let alternate = basicLabels ? control.label : control.plainLabel
            tools.append(Self(id: control.id, title: label.text(for: language), alternateTitle: alternate.text(for: language),
                              symbol: control.parameterSymbol,
                              group: control.group, basic: control.level == "basic", specialty: nil))
        }
        // Keep common entry points above the individual channel controls.
        let firstIDs = ["light.exposure", "light.contrast", CurveChannel.master.controlId, "geometry",
                        model.isRaw ? "wb.kelvin" : "color.warmth", "color.saturation", "grading", "light.dehaze"]
        let first = firstIDs.compactMap { id in tools.first { $0.id == id } }
        return first + tools.filter { !firstIDs.contains($0.id) }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query)
            || alternateTitle?.localizedCaseInsensitiveContains(query) == true
            || id.localizedCaseInsensitiveContains(query)
    }

    /// Include staged controls so the Edited filter can take the user back to a draft.
    @MainActor func isEdited(in model: EditorModel) -> Bool {
        let recipe = model.info.recipe
        if let operations = model.manualDraft?.operations {
            let prefix: String
            switch specialty {
            case .analysis: return model.hasAnalysisPreview
            case .lut: return model.previewLUT != nil
            case .mask: return model.previewMask != nil
            case .geometry, .grading, .point, .local, .frame: prefix = id + "."
            case nil:
                if id == CurveChannel.master.controlId {
                    return CurveChannel.allCases.contains { model.curvePoints($0) != EditRecipe.neutral[$0] }
                }
                if let spec = model.schema.controls.first(where: { $0.id == id }) {
                    return model.currentValue(spec) != spec.defaultValue
                }
                return false
            }
            if operations.contains(where: { $0.controlId.hasPrefix(prefix) && $0.op != "reset" }) { return true }
        }
        switch specialty {
        case .analysis: return false
        case .local: return LocalAdjustmentLayer.slots.contains { recipe[local: $0] != .init() }
        case .point: return recipe.pointColors?.contains { $0 != PointColor() } == true
        case .frame: return recipe.framing.style != 0
        case .geometry:
            return recipe.geometryCrop != EditRecipe.neutral.geometryCrop || recipe.geometryRotate90 != 0
                || recipe.geometryStraighten != 0 || recipe.geometryFlipH || recipe.geometryFlipV
        case .grading: return recipe.grading != EditRecipe.neutral.grading
        case .lut: return recipe.lookLut != nil
        case .mask: return recipe.lookMask != nil
        case nil:
            if id == CurveChannel.master.controlId {
                return CurveChannel.allCases.contains { recipe[$0] != EditRecipe.neutral[$0] }
            }
            guard let spec = model.schema.controls.first(where: { $0.id == id }),
                  case .number(let value) = model.inspection.controlValues?[id] else { return false }
            return .number(value) != spec.defaultValue
        }
    }

    func shelfTitle(_ language: AppLanguage) -> String {
        switch id {
        case "geometry": language.text("Crop", "裁切")
        case "color.warmth": language.text("Warmth", "冷暖")
        case "wb.kelvin": language.text("Temperature", "色温")
        default: title
        }
    }
}

private struct ToolGlyph: View {
    let symbol: String
    let size: CGFloat

    var body: some View {
        if symbol == "point.topleft.down.to.point.bottomright.curvepath" {
            Canvas { context, area in
                let w = area.width, h = area.height
                var path = Path()
                path.move(to: CGPoint(x: 1, y: 1))
                path.addLine(to: CGPoint(x: 1, y: h - 1))
                path.addLine(to: CGPoint(x: w - 1, y: h - 1))
                path.move(to: CGPoint(x: 1, y: h - 5))
                path.addCurve(to: CGPoint(x: w - 1, y: 2),
                              control1: CGPoint(x: w * 0.65, y: h - 5),
                              control2: CGPoint(x: w * 0.35, y: 2))
                context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                context.fill(Path(ellipseIn: CGRect(x: w / 2 - 3, y: h / 2 - 4.5, width: 6, height: 6)), with: .foreground)
            }
            .frame(width: size, height: size)
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: .regular))
        }
    }
}

struct QuickTools: View {
    let model: EditorModel
    let language: AppLanguage
    let favorites: Set<String>
    let select: (StudioTool) -> Void
    @Binding var showingAll: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .footnote) private var shortcutWidth: CGFloat = 68
    @ScaledMetric(relativeTo: .footnote) private var shortcutLines: CGFloat = 34

    var body: some View {
        let accessible = textSize.isAccessibilitySize
        let allButtonWidth: CGFloat = accessible ? max(118, shortcutWidth * 0.86) : 70
        let available = StudioTool.available(in: model, language: language)
        let defaults = ["light.exposure", model.isRaw ? "wb.kelvin" : "color.warmth", CurveChannel.master.controlId, "geometry"]
        let tools = available.filter { favorites.contains($0.id) } + defaults.compactMap { id in
            available.first { $0.id == id && !favorites.contains(id) }
        }
        GeometryReader { geometry in
            let minimum = accessible ? max(146, shortcutWidth) : 62
            let width = max(minimum, (geometry.size.width - allButtonWidth - 1) / (accessible ? 2 : 4))
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(tools) { tool in
                            Button { if !showingAll { select(tool) } } label: {
                                shortcut(tool.symbol, title: tool.shelfTitle(language))
                                    .frame(width: width)
                            }
                            .accessibilityLabel(tool.title)
                            .accessibilityIdentifier("quick.\(tool.id)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                Divider().frame(height: 27)
                Button { showingAll = true } label: {
                    shortcut("square.grid.2x2", title: language.text("All tools", "全部工具")).frame(width: allButtonWidth)
                }
                .accessibilityIdentifier("adjust.toolbox")
            }
            .buttonStyle(.plain)
        }
        .frame(height: accessible ? max(104, shortcutLines + 36) : 72)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 20).onChanged { drag in
            let upward = -drag.translation.height
            if !showingAll && upward >= 32 && upward > abs(drag.translation.width) * 1.5 { showingAll = true }
        })
        .padding(.horizontal, 4)
    }

    private func shortcut(_ symbol: String, title: String) -> some View {
        VStack(spacing: 5) {
            ToolGlyph(symbol: symbol, size: 24)
            Text(title).font(.footnote.weight(.medium)).lineLimit(2).minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 60)
        .contentShape(Rectangle())
    }
}

struct Toolbox: View {
    static let openFraction = 0.55

    let model: EditorModel
    let language: AppLanguage
    let currentID: String?
    let favorites: Set<String>
    let select: (StudioTool) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var scope = Scope.all
    @State private var search = ""
    @FocusState private var searching: Bool
    @State private var detent: PresentationDetent = .fraction(Toolbox.openFraction)

    enum Scope: String, CaseIterable {
        case all, edited, basic, favorites, light, color, detail, geometry

        func title(_ language: AppLanguage) -> String {
            switch self {
            case .all: language.text("All", "全部")
            case .edited: language.text("Edited", "已调整")
            case .basic: language.text("Basic", "基础")
            case .favorites: language.text("Starred", "收藏")
            case .light: language.text("Light", "光影")
            case .color: language.text("Color", "色彩")
            case .detail: language.text("Detail", "细节")
            case .geometry: language.text("Geometry", "构图")
            }
        }

        func includes(_ tool: StudioTool, favorites: Set<String>, edited: Set<String>) -> Bool {
            switch self {
            case .all: true
            case .edited: edited.contains(tool.id)
            case .basic: tool.basic
            case .favorites: favorites.contains(tool.id)
            case .light: tool.group == "light"
            case .color: ["color", "wb", "grading", "hsl"].contains(tool.group)
            case .detail: ["detail", "effects"].contains(tool.group)
            case .geometry: tool.group == "geometry"
            }
        }
    }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let tools = StudioTool.available(in: model, language: language, basicLabels: scope == .basic)
        let edited = Set(tools.filter { $0.isEdited(in: model) }.map(\.id))
        let scopes = Scope.allCases.filter { $0 != .edited || !edited.isEmpty }
        let visible = tools.filter {
            scope.includes($0, favorites: favorites, edited: edited) && $0.matches(query)
        }
        let columnCount = textSize.isAccessibilitySize ? 2 : 4
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(language.text("Find a tool", "搜索工具"), text: $search)
                        .focused($searching).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.search).accessibilityIdentifier("tools.search")
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .accessibilityLabel(language.text("Clear search", "清除搜索"))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 42)
                .background(.primary.opacity(0.055), in: Capsule())
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.medium)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).photoGlass(in: Circle(), interactive: true)
                .accessibilityLabel(language.text("Close", "关闭")).accessibilityIdentifier("tools.close")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(scopes, id: \.self) { item in
                        let selected = item == scope
                        Button {
                            scope = item
                        } label: {
                            Text(item.title(language)).font(.subheadline.weight(selected ? .semibold : .regular))
                                .padding(.horizontal, 12).padding(.vertical, 5).frame(minHeight: 31)
                                .background(selected ? Color.primary.opacity(0.10) : .clear, in: Capsule())
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("tools.scope.\(item.rawValue)")
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden).buttonStyle(.plain)
            Divider().padding(.horizontal, 16)
            if visible.isEmpty {
                if scope == .favorites && query.isEmpty {
                    ContentUnavailableView(language.text("No starred tools", "暂无收藏工具"), systemImage: "star",
                        description: Text(language.text("Tap the star beside a tool in the editor.", "轻点参数旁的星标即可收藏。")))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columnCount), spacing: 4) {
                        ForEach(visible) { tool in tile(tool, edited: edited.contains(tool.id)) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                .id(scope)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .padding(.top, 22)
        .sensoryFeedback(.selection, trigger: scope)
        .onChange(of: searching) { _, focused in if focused { detent = .large } }
        .presentationDetents([.fraction(Self.openFraction), .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
    }

    private func tile(_ tool: StudioTool, edited: Bool) -> some View {
        let selected = currentID == tool.id
        let readout = edited && tool.specialty == nil
            ? model.schema.controls.first { $0.id == tool.id && $0.kind == "number" }.map { $0.formattedNumber(model.number($0)) }
            : nil
        return Button {
            if !selected { select(tool) }
            dismiss()
        } label: {
            VStack(spacing: 5) {
                ToolGlyph(symbol: tool.symbol, size: 26)
                    .frame(width: 40, height: 38)
                    .background(selected ? Color.primary.opacity(0.12) : .clear, in: .rect(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        if favorites.contains(tool.id) {
                            Image(systemName: "star.fill").font(.system(size: 8)).offset(x: 2)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if edited { Circle().frame(width: 5, height: 5) }
                    }
                VStack(spacing: 1) {
                    Text(verbatim: tool.title).font(.footnote.weight(selected ? .semibold : .regular))
                        .multilineTextAlignment(.center).lineLimit(2)
                    if let readout {
                        Text(readout).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .top)
            }
            .padding(.top, 3).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(tool.title)
        .accessibilityValue(readout ?? (edited ? Scope.edited.title(language) : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("control.\(tool.id)")
    }
}
