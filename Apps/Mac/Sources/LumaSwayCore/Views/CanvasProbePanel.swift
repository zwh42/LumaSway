import SwiftUI

struct CanvasProbePanel: View {
    @Bindable var vm: EditorViewModel
    @State private var values: [Int: Pair] = [:]
    @State private var inspectPixels = false
    @State private var showRGB = false
    @State private var failed = false
    private var zh: Bool { vm.language == .zhCN }

    private struct Pair {
        let before, after: CanvasProbe.Reading
    }

    private struct Input: Equatable {
        let project: String
        let before, after: EditRecipe
        let points: [CGPoint]
    }

    private var input: Input? {
        guard let project = vm.inspect, !vm.probePins.isEmpty, let baseline = vm.probeBaseline else { return nil }
        return Input(project: project.projectPath, before: baseline, after: vm.canvas.renderedRecipe, points: vm.probePins)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(ProbeTool.allCases.filter { $0 != .mask }, id: \.self) { tool in
                        Button {
                            vm.pointColorSlot = nil
                            vm.probeHint = nil
                            vm.probeTool = tool
                            if tool != .off { vm.showSplitCompare = false; vm.peekingOriginal = false }
                        } label: { Label(tool.name(zh), systemImage: tool == vm.probeTool ? "checkmark" : tool.symbol) }
                        .disabled(tool != .off && tool != .pin && !vm.canAdjust)
                    }
                } label: {
                    Label(vm.probeTool == .off ? (zh ? "画面取样与调色" : "Sample & adjust") : vm.probeTool.name(zh),
                          systemImage: vm.probeTool == .off ? "scope" : vm.probeTool.symbol)
                }.menuStyle(.borderlessButton).fixedSize()
                Spacer(minLength: 1)
                Button(zh ? "100% 查焦" : "100% detail") { inspectPixels = true }
                    .help(zh ? "原尺寸像素检查" : "Inspect at full resolution")
                    .disabled(vm.probeSession == nil)
                if !vm.probePins.isEmpty {
                    Button(showRGB ? "RGB" : "L* C*") { showRGB.toggle() }.help(zh ? "切换读数" : "Switch readings")
                    Button { vm.probePins = []; vm.probeBaseline = nil; values = [:] } label: {
                        Image(systemName: "trash")
                    }.help(zh ? "清空取样点" : "Clear pins")
                }
                if vm.probeTool != .off {
                    Button { vm.probeTool = .off; vm.probeHint = nil } label: { Image(systemName: "xmark.circle") }
                        .help(zh ? "返回浏览" : "Return to navigation")
                }
            }
            if vm.probeTool == .repair { RepairSlotPicker(vm: vm) }
            if let hint = vm.probeHint {
                Text(hint).lineLimit(2)
            } else if vm.probeTool != .off {
                Text(instruction).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !vm.probePins.isEmpty {
                HStack {
                    Text(zh ? "基准 → 编辑预览" : "Baseline → Edit preview")
                    Spacer()
                    Button(zh ? "更新基准" : "Set baseline") { vm.probeBaseline = vm.canvas.renderedRecipe }
                }.foregroundStyle(.secondary)
                ForEach(vm.probePins.indices, id: \.self) { i in
                    HStack {
                        Text("\(i + 1)").fontWeight(.semibold)
                        if let pair = values[i] {
                            Text(text(pair.before) + " → " + text(pair.after)).minimumScaleFactor(0.75).lineLimit(1)
                        } else {
                            Text(failed ? (zh ? "读取失败" : "Unavailable") : (zh ? "画外或等待取样" : "Outside or pending"))
                        }
                        Spacer(minLength: 0)
                        Button {
                            guard vm.probePins.indices.contains(i) else { return }
                            vm.probePins.remove(at: i)
                            if vm.probePins.isEmpty { vm.probeBaseline = nil }
                            values = [:]
                        } label: { Image(systemName: "minus.circle") }.help(zh ? "移除取样点" : "Remove pin")
                    }
                }
            }
        }.padding(.horizontal, 14).padding(.vertical, 6)
        .font(.caption.monospacedDigit()).buttonStyle(.plain)
        .sheet(isPresented: $inspectPixels) {
            if let session = vm.probeSession, let project = vm.inspect {
                PixelInspection(session: session, recipe: vm.canvas.renderedRecipe,
                                classification: project.classification, zh: zh)
            }
        }
        .task(id: input) { await update(input) }
    }

    private var instruction: String {
        switch vm.probeTool {
        case .repair: zh ? "从污点拖向干净区域。可在专业面板调整半径。" : "Drag from the spot to a clean area. Set radius in Pro."
        case .mask: zh ? "点按照片放置蒙版中心。" : "Click to place the mask center."
        case .pin: zh ? "点按照片固定样区，最多 4 处。" : "Click to pin up to four samples."
        case .whiteBalance: zh ? "点按未过曝的白色或中性灰区域。" : "Click an unclipped white or gray area."
        default: zh ? "上下拖动调整全图相近颜色。松手保存一步。" : "Drag vertically to adjust similar colors globally. Release to save."
        }
    }

    private func text(_ reading: CanvasProbe.Reading) -> String {
        showRGB ? reading.rgb : String(format: "%.1f  %.1f", reading.labD65[0], reading.chroma)
    }

    private func update(_ input: Input?) async {
        guard let input, let session = vm.probeSession, let project = vm.inspect else { values = [:]; return }
        let size = project.previewSourceSize(scrub: true)
        var ids = [Int](), before = [CropRect](), after = [CropRect]()
        for (i,p) in input.points.enumerated() {
            guard let a = input.before.projectedFocusPoint(p, sourceSize: size),
                  let b = input.after.projectedFocusPoint(p, sourceSize: size) else { continue }
            ids.append(i)
            before.append(CanvasProbe.patch(a))
            after.append(CanvasProbe.patch(b))
        }
        failed = false
        values = [:]
        guard !ids.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(80))
            let base = CanvasProbe(recipe: input.before, probe: .init(mode: "monitor", regions: before))
            let current = CanvasProbe(recipe: input.after, probe: .init(mode: "monitor", regions: after))
            let readings = try await Task.detached(priority: .userInitiated) {
                let a = try session.probe(base).samples ?? []
                let b = input.before == input.after ? a : try session.probe(current).samples ?? []
                return zip(a,b).map { Pair(before: $0, after: $1) }
            }.value
            guard !Task.isCancelled else { return }
            values = Dictionary(uniqueKeysWithValues: zip(ids, readings))
        } catch { if !Task.isCancelled { failed = true } }
    }
}

struct CanvasProbeOverlay: View {
    let vm: EditorViewModel
    let frame: CGRect
    let project: ProjectInspect
    @State private var trace: DragGesture.Value?
    @State private var drag: TargetDrag?
    private var zh: Bool { vm.language == .zhCN }
    private var size: CGSize { project.previewSourceSize(scrub: !vm.canvas.isHiRes) }

    private struct TargetDrag {
        let token = UUID()
        let recipe: EditRecipe
        let revision: UInt64
        let axis: ProbeTool
        let region: CropRect
        var weights: [Double]?
        var delta: Double = 0
        var released = false
    }

    var body: some View {
        ZStack {
            ForEach(Array(vm.probePins.enumerated()), id: \.offset) { i, pin in
                if let p = vm.canvas.renderedRecipe.projectedFocusPoint(pin, sourceSize: size) {
                    Text("\(i+1)").font(.caption.bold()).foregroundStyle(.white)
                        .frame(width: 20, height: 20).background(.black, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        .position(x: frame.minX + p.x * frame.width, y: frame.minY + p.y * frame.height)
                        .allowsHitTesting(false)
                }
            }
            if vm.probeTool == .repair {
                repairGuide.allowsHitTesting(false)
            }
            if vm.probeTool != .off {
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { event in
                            if vm.probeTool == .repair { trace = event }
                            if vm.probeTool.isDrag { adjust(event, released: false) }
                        }.onEnded { event in
                            if vm.probeTool.isDrag { adjust(event, released: true) }
                            else if vm.probeTool == .repair { trace = nil; repair(event) }
                            else { sample(event.location) }
                        })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onChange(of: vm.probeTool) { cancel() }
        .onChange(of: project.currentRevision) { drag = nil }
        .onDisappear { cancel() }
    }

    private func coordinates(_ location: CGPoint) -> (CGPoint,CGPoint)? {
        guard frame.contains(location), frame.width > 0, frame.height > 0 else { return nil }
        let p = CGPoint(x: (location.x - frame.minX) / frame.width, y: (location.y - frame.minY) / frame.height)
        guard let original = vm.canvas.renderedRecipe.probeSource(at: p, size: size) else { return nil }
        return (p,original)
    }

    private func sample(_ location: CGPoint) {
        guard let (_,p) = coordinates(location) else { return }
        vm.probeHint = nil
        if vm.probeTool == .mask, vm.canAdjust {
            vm.commitMaskCenter(slot: vm.maskPositionSlot, second: vm.maskPositionSecond, x: p.x, y: p.y)
            vm.probeTool = .off
        } else if vm.probeTool == .pin {
            guard vm.probePins.count < 4 else {
                vm.probeHint = zh ? "已有四个点，请先移除一个。" : "Remove a pin to add another."
                return
            }
            if vm.probePins.isEmpty { vm.probeBaseline = vm.canvas.renderedRecipe }
            vm.probePins.append(p)
        } else if vm.probeTool == .whiteBalance, vm.canAdjust, let session = vm.probeSession {
            do {
                let request = CanvasProbe(recipe: project.recipe, probe: .init(mode: "whiteBalance", x: p.x, y: p.y))
                let ops = try session.probe(request).operations ?? []
                vm.commitProbe(ops, title: vm.probeTool.name(zh))
                vm.probeTool = .off
            } catch { vm.probeHint = zh ? "请改选明暗适中的中性灰区域。" : error.localizedDescription }
        }
    }

    private var repairGuide: some View {
        let spot = project.recipe[repair: vm.repairSlot]
        func location(_ p: CGPoint) -> CGPoint? {
            guard let uv = project.recipe.projectedFocusPoint(p, sourceSize: size) else { return nil }
            return CGPoint(x: frame.minX + uv.x * frame.width, y: frame.minY + uv.y * frame.height)
        }
        return Canvas { context, _ in
            guard trace != nil || spot.opacity > 0,
                  let start = trace?.startLocation ?? location(CGPoint(x: spot.x, y: spot.y)),
                  let end = trace?.location ?? location(CGPoint(x: spot.sourceX, y: spot.sourceY)) else { return }
            let radius = max(4, spot.radius * min(frame.width, frame.height))
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            for p in [start, end] {
                path.addEllipse(in: CGRect(x: p.x-radius, y: p.y-radius, width: 2*radius, height: 2*radius))
            }
            context.stroke(path, with: .color(.black), lineWidth: 3)
            context.stroke(path, with: .color(.white), lineWidth: 1)
        }
    }

    private func repair(_ event: DragGesture.Value) {
        guard vm.canAdjust, let (_, p) = coordinates(event.startLocation), let (_, q) = coordinates(event.location),
              hypot(event.translation.width, event.translation.height) >= 3 else { return }
        let slot = vm.repairSlot
        let strength = project.recipe[repair: slot].opacity
        let changes = [("x", p.x), ("y", p.y), ("sourceX", q.x), ("sourceY", q.y),
                       ("opacity", CGFloat(strength > 0 ? strength : 1))]
        vm.commitProbe(changes.map { EditOperationPayload(op: "set", id: "repair.\(slot)." + $0.0,
                                                           value: .number(Double($0.1))) },
                       title: ProbeTool.repair.name(zh))
    }

    private func adjust(_ event: DragGesture.Value, released: Bool) {
        guard vm.canAdjust, let session = vm.probeSession else { cancel(); return }
        if drag == nil {
            guard let (_,p) = coordinates(event.startLocation), vm.draftRecipe == project.recipe,
                  let point = project.recipe.projectedFocusPoint(p, sourceSize: project.previewSourceSize(scrub: true)) else { return }
            let item = TargetDrag(recipe: project.recipe, revision: project.currentRevision, axis: vm.probeTool, region: CanvasProbe.patch(point))
            drag = item
            let request = CanvasProbe(recipe: item.recipe, probe: .init(mode: "target", region: item.region, axis: item.axis.rawValue, delta: 0))
            Task {
                let result = await Task.detached(priority: .userInitiated) { try? session.probe(request) }.value
                guard drag?.token == item.token, vm.probeSession === session else { return }
                guard let weights = result?.weights else {
                    vm.probeHint = zh ? "无法确定色相，请选择色彩更明显的区域。" : "No reliable hue. Choose a more colorful area."
                    drag = nil
                    return
                }
                drag?.weights = weights
                preview(session)
            }
        }
        drag?.delta = min(200, max(-200, -event.translation.height / 1.5))
        drag?.released = released
        preview(session)
    }

    private func preview(_ session: RustSession) {
        guard let d = drag, let weights = d.weights else { return }
        guard vm.canAdjust, d.revision == vm.inspect?.currentRevision, vm.probeTool == d.axis else { cancel(); return }
        let options = CanvasProbe.Options(mode: "target", region: d.region, axis: d.axis.rawValue, delta: d.delta)
        do {
            let ops = try session.probe(.init(recipe: d.recipe, probe: options, weights: weights)).operations ?? []
            var recipe = d.recipe
            for op in ops {
                if let key = ManualAdjustment.paths[op.controlId], case .number(let value) = op.value {
                    recipe[keyPath: key] = value
                }
            }
            vm.draftRecipe = recipe
            vm.probeHint = ops.map { (vm.controlSpec(for: $0.controlId)?.label.text(for: vm.language) ?? $0.controlId) + " " + ($0.value?.shortDisplay ?? "") }.joined(separator: " · ")
            if d.released {
                drag = nil
                if ops.isEmpty { vm.probeHint = nil; vm.requestHiResRender() }
                else { vm.commitProbe(ops, title: d.axis.name(zh)) }
            } else { vm.requestInteractiveRender() }
        } catch { cancel(); vm.probeHint = error.localizedDescription }
    }

    private func cancel() {
        trace = nil
        if let d = drag, d.revision == vm.inspect?.currentRevision, project.projectPath == vm.inspect?.projectPath, vm.canAdjust {
            vm.draftRecipe = d.recipe
            vm.requestHiResRender()
        }
        drag = nil
    }
}

struct RepairSlotPicker: View {
    @Bindable var vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        HStack {
            Picker(zh ? "修复点" : "Spot", selection: $vm.repairSlot) {
                ForEach(1...3, id: \.self) { number in
                    Text(String(number) + (vm.draftRecipe[repair: number].opacity > 0 ? " •" : "")).tag(number)
                }
            }.pickerStyle(.segmented)
            Button(zh ? "清除" : "Clear") {
                let edits = ManualAdjustment.repairFields.map {
                    EditOperationPayload(op: "reset", id: "repair.\(vm.repairSlot)." + $0, value: nil)
                }
                vm.commitProbe(edits, title: zh ? "移除修复点" : "Remove repair")
            }.disabled(!vm.canAdjust || vm.draftRecipe[repair: vm.repairSlot] == RepairSpot())
        }
    }
}
