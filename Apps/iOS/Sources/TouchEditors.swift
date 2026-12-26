import SwiftUI

struct SamplingSheet: View {
    let model: EditorModel
    let language: AppLanguage
    let slot: Int
    let second: Bool
    @State private var image: CGImage?
    @State private var error: String?
    @State private var location: CGPoint?
    @Environment(\.dismiss) private var dismiss
    private var point: Bool { model.specialty == .point }
    private var title: String { point ? language.text("Sample photo", "画面取色") : language.text("Position mask", "定位蒙版") }
    var body: some View {
        NavigationStack {
            VStack {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .overlay {
                            GeometryReader { proxy in
                                let size = proxy.size
                                if let location {
                                    Image(systemName: "scope").font(.title).foregroundStyle(.white).shadow(radius: 1)
                                        .position(x: location.x * size.width, y: location.y * size.height)
                                }
                                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                                    location = CGPoint(x: min(1, max(0, drag.location.x / size.width)),
                                                       y: min(1, max(0, drag.location.y / size.height)))
                                })
                            }
                        }
                } else if let error { Text(error) } else { ProgressView() }
                Text(point ? language.text("Tap a color after HSL.", "轻点 HSL 调整后的颜色。") :
                        language.text("Drag to position on the uncropped original.", "在未裁切原片上拖动定位。")).font(.footnote)
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { apply() }.disabled(location == nil)
                }
            }
        }
        .task {
            let session = model.session, recipe = model.info.recipe.pointSamplingRecipe, sample = point
            do {
                image = try await Task.detached {
                    try sample ? session.renderPreview(recipe: recipe) : session.renderOriginal()
                }.value
            } catch { self.error = error.localizedDescription }
        }
    }
    private func apply() {
        guard let location, let image else { return }
        if point {
            let x = min(CGFloat(image.width - 1), floor(location.x * CGFloat(image.width)))
            let y = min(CGFloat(image.height - 1), floor(location.y * CGFloat(image.height)))
            guard let color = PointColor.sample(x: x, y: y, in: image) else { return }
            let p = "point.\(slot)."
            model.stageScalars([p+"red": color.red, p+"green": color.green, p+"blue": color.blue, p+"enabled": 1], label: title)
        } else {
            let p = "local.\(slot)." + (second ? "b." : "a.")
            model.stageScalars([p+"x": location.x, p+"y": location.y], label: title)
        }
        dismiss()
    }
}

struct MobileCrop: View {
    let model: EditorModel
    let language: AppLanguage
    @State var recipe: EditRecipe
    @State private var image: CGImage?
    @State private var error: String?
    @State private var start: CropRect?
    @State private var aspect = CropAspect.free
    @State private var guide = CompositionGuide.automatic
    @State private var custom = false
    @State private var w = "3"
    @State private var h = "2"
    @Environment(\.dismiss) private var dismiss
    private var size: CGSize { model.info.pixelSize(after: recipe.geometryRotate90) }
    private var ratio: Double? { custom ? CropAspect.customRatio(width: w, height: h) : aspect.ratio(in: size) }
    private var title: String { language.text("Crop & guides", "自由裁切与辅助线") }
    private var full: EditRecipe {
        var r = recipe
        r.frame = nil
        r.geometryCrop = .identity
        return r
    }
    var body: some View {
        NavigationStack {
            VStack {
                Spacer()
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .overlay { GeometryReader { proxy in overlay(proxy.size) } }
                        .padding(22)
                } else if let error { Text(error) } else { ProgressView() }
                Spacer()
                let r = recipe.geometryCrop.frame(in: size)
                Text("\(Int(r.width.rounded())) × \(Int(r.height.rounded())) px").monospacedDigit()
                Text(guide.tip(aspect: r.width / r.height, language: language)).font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Menu(custom ? language.text("Custom", "自定") : aspect.label(language)) {
                        ForEach(CropAspect.allCases, id: \.self) { a in
                            Button(a.label(language)) { custom = false; aspect = a; fit() }
                        }
                        Button(language.text("Custom", "自定")) { custom = true; fit() }
                    }
                    Picker(language.text("Guide", "辅助线"), selection: $guide) {
                        ForEach(CompositionGuide.allCases, id: \.self) { g in Text(g.label(language)).tag(g) }
                    }
                    Button(language.text("Reset", "重置")) { custom = false; aspect = .free; recipe.geometryCrop = .identity }
                }
                if custom {
                    HStack {
                        TextField(language.text("Width", "宽"), text: $w)
                        Text("∶")
                        TextField(language.text("Height", "高"), text: $h)
                    }.keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                        .onChange(of: ratio) { fit() }
                }
            }.padding(.horizontal)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        let other = model.manualDraft?.operations.filter {
                            !$0.controlId.hasPrefix("geometry.") || $0.controlId == "geometry.straighten"
                        } ?? []
                        model.stageGroup(other + recipe.cropOperations(from: model.info.recipe), label: title)
                        dismiss()
                    }.disabled(image == nil || (custom && ratio == nil))
                }
            }
        }.task {
            do { image = try await CropEditSession(project: model.info, session: model.session).preview(recipe: full) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func fit() {
        if let ratio { recipe.geometryCrop = recipe.geometryCrop.fitted(to: ratio, in: size) }
    }

    private func overlay(_ bounds: CGSize) -> some View {
        let rect = recipe.geometryCrop.frame(in: bounds)
        let lines = guide.geometry(for: rect.width / rect.height).lines
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                var backdrop = Path(CGRect(origin: .zero, size: bounds))
                backdrop.addRect(rect)
                context.fill(backdrop, with: .color(.black.opacity(0.56)), style: FillStyle(eoFill: true))
                var path = Path(rect)
                for (p, q) in lines {
                    path.move(to: CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height))
                    path.addLine(to: CGPoint(x: rect.minX + q.x * rect.width, y: rect.minY + q.y * rect.height))
                }
                context.stroke(path, with: .color(.white), lineWidth: 1)
            }
            .contentShape(Rectangle()).gesture(drag(nil, bounds))
            ForEach(CropCorner.allCases, id: \.self) { corner in
                Circle().fill(.white).frame(width: 14, height: 14).shadow(radius: 2)
                    .frame(width: 44, height: 44).contentShape(Rectangle()).gesture(drag(corner, bounds))
                    .position(corner.point(in: rect))
            }
        }.coordinateSpace(name: "crop")
    }
    private func drag(_ corner: CropCorner?, _ bounds: CGSize) -> some Gesture {
        DragGesture(coordinateSpace: .named("crop")).onChanged { event in
            let initial = start ?? recipe.geometryCrop
            start = initial
            let dx = event.translation.width / bounds.width, dy = event.translation.height / bounds.height
            if let corner {
                recipe.geometryCrop = initial.resized(corner, delta: CGSize(width: dx * size.width, height: dy * size.height),
                                                      in: size, ratio: ratio)
            } else { recipe.geometryCrop = initial.moved(dx: dx, dy: dy) }
        }.onEnded { _ in start = nil }
    }
}

struct PaintMaskButton: View {
    let model: EditorModel
    let language: AppLanguage
    @State private var kind: VisionMask?
    var body: some View {
        Menu(language.text("Create a mask", "创建蒙版"), systemImage: "paintbrush") {
            ForEach(VisionMask.allCases.filter { $0 != .current || model.info.recipe.lookMask != nil }) { option in Button(option.title(language == .zhCN)) { kind = option } }
        }.sheet(item: $kind) { option in PaintSheet(model: model, language: language, kind: option) }
    }
}

private struct PaintSheet: View {
    let model: EditorModel
    let language: AppLanguage
    let kind: VisionMask
    @State private var image: CGImage?
    @State private var brush: MaskBrush?
    @State private var points = [CGPoint]()
    @State private var diameter: CGFloat = 26
    @State private var tool = PaintTool.brush
    @State private var feather = 0.35
    @State private var tolerance = 0.28
    @State private var maskOnly = false
    @State private var failure: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss
    private var zh: Bool { language == .zhCN }
    var body: some View {
        NavigationStack {
            VStack {
                if let brush, let image {
                    GeometryReader { proxy in
                        ZStack {
                            Image(decorative: image, scale: 1).resizable().scaledToFit()
                            Image(decorative: brush.image, scale: 1).resizable().scaledToFit().opacity(maskOnly ? 1 : 0.48)
                            Canvas { context, _ in
                                context.clip(to: Path(brush.fitted(in: proxy.size)))
                                if !tool.sampling, let first = points.first {
                                    var line = Path()
                                    line.addLines(points)
                                    let paint = GraphicsContext.Shading.color(tool == .erase ? .black : .white)
                                    context.fill(Path(ellipseIn: MaskBrush.dot(at: first, diameter: diameter)), with: paint)
                                    context.stroke(line, with: paint, style: StrokeStyle(lineWidth: diameter, lineCap: .round, lineJoin: .round))
                                }
                            }
                        }.contentShape(Rectangle()).gesture(paint(in: proxy.size))
                    }
                    Toggle(zh ? "仅看蒙版" : "Mask only", isOn: $maskOnly)
                    PaintControls(zh: zh, tool: $tool, diameter: $diameter, feather: $feather, tolerance: $tolerance)
                    HStack {
                        Button(zh ? "撤销" : "Undo") { self.brush?.undo() }.disabled(!brush.canUndo)
                        Spacer()

                        Button(zh ? "复原" : "Reset") { self.brush?.reset() }
                    }
                } else if failure == nil { ProgressView() }
                if let failure { Text(failure) }
            }.padding().disabled(saving)
            .navigationTitle(kind.title(zh)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "预览" : "Preview") { save() }.disabled(saving || brush == nil || (kind == .manual && brush?.strokeCount == 0))
                }
            }
        }.interactiveDismissDisabled(saving)
        .task {
            let session = model.session
            do {
                let (source, mask) = try await Task.detached {
                    let source = try session.renderOriginal()
                    if kind == .current {
                        return (source, try session.currentMask(width: source.width, height: source.height))
                    }
                    return (source, try kind.checkedSelection(from: source))
                }.value
                image = source
                brush = MaskBrush(mask)
            } catch let error as VisionMask.Skipped {
                failure = error.message(zh)
            } catch { failure = zh ? "无法生成选区，请尝试手绘。" : "Selection unavailable. Try painting a mask." }
        }
    }

    private func paint(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            if points.isEmpty { points.append(value.startLocation) }
            points.append(value.location)
        }.onEnded { _ in
            defer { points = [] }
            do { try brush?.apply(points, in: size, tool: tool, diameter: diameter, feather: feather, tolerance: tolerance, source: image); failure = nil }
            catch { failure = zh ? "无法绘制。" : "Drawing failed." }
        }
    }

    private func save() {
        guard let mask = brush?.image else { return }
        saving = true
        Task {
            defer { saving = false }
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: file) }
            do {
                try await Task.detached { try VisionMask.png(mask).write(to: file, options: .completeFileProtection) }.value
                await model.importMask(file, language: language)
                dismiss()
            } catch { failure = error.localizedDescription }
        }
    }
}
