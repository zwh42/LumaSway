import SwiftUI

struct ReviewPoint: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var goal: Goal
    enum Goal: String, Codable, CaseIterable, Sendable {
        case highlights, neutral, skin, color, brighten, shadows
        func label(_ zh: Bool) -> String {
            switch self {
            case .highlights: zh ? "保留高光" : "Protect highlights"
            case .neutral: zh ? "保持中性" : "Keep neutral"
            case .skin: zh ? "保护肤色" : "Protect skin tone"
            case .color: zh ? "保留颜色" : "Preserve color"
            case .brighten: zh ? "提亮主体" : "Lift subject"
            case .shadows: zh ? "保持暗部" : "Keep shadows"
            }
        }
    }
}

struct ReviewInput: Encodable, Equatable, Sendable {
    let plan: EditPlanPayload
    let strength: Double
    let points: [ReviewPoint]
}

struct ProposalReview: Codable, Sendable {
    struct Metrics: Codable, Sendable {
        let nearWhite, nearBlack, saturated, median: Double
        func summary(_ zh: Bool) -> String {
            String(format: zh ? "近白 %.2f%%，近黑 %.2f%%，高饱和 %.2f%%" :
                "Near white %.2f%%, near black %.2f%%, high saturation %.2f%%",
                   nearWhite * 100, nearBlack * 100, saturated * 100)
        }
    }
    struct Check: Codable, Sendable {
        let point: ReviewPoint
        let before: [Double]
        let after: [Double]?
        let deltaE: Double?
        let failed: Bool?
    }
    struct Alternative: Codable, Sendable { let strength: Double; let metrics: Metrics }
    let before, after: Metrics
    let risks, confirm: [String]
    let checks: [Check]
    let targets: [String: Double]
    let alternative: Alternative?
    let comparable: Bool

    func reasons(_ zh: Bool) -> String {
        let names = ["highlights": ("近白面积增加", "More near white"), "shadows": ("暗部变化", "Shadow change"),
                     "saturation": ("高饱和面积增加", "More saturated pixels"), "exposure": ("曝光", "Exposure"),
                     "whiteBalance": ("白平衡", "White balance"), "crop": ("大幅裁切", "Large crop"),
                     "local": ("已有局部调整", "Existing local edits"), "geometry": ("取样位置已改变", "Samples moved"),
                     "point": ("保护点未达标", "Missed point goal")]
        return (risks + confirm.filter { !risks.contains($0) }).map { id in
            guard let pair = names[id] else { return id }
            return zh ? pair.0 : pair.1
        }.joined(separator: " · ")
    }

    func draft(_ zh: Bool, intent: String, focus: String? = nil) -> String {
        let values = targets.keys.sorted().map { "\($0)=\(String(format: "%.4g", targets[$0]!))" }.joined(separator: ", ")
        let points = checks.map { check in
            let delta = check.deltaE.map { String(format: "%.1f", $0) } ?? "—"
            let state = check.failed.map { $0 ? (zh ? "未达标" : "miss") : (zh ? "达标" : "met") } ?? "—"
            return check.point.description(zh) + " ΔE00 \(delta) " + state
        }.joined(separator: "\n")
        let task = zh ? "根据复测微调一次，保留原意。基于已应用配方给出完整替代方案，数值为绝对目标。"
                      : "Refine once using measurements. Return a complete replacement from the committed recipe with absolute targets."
        let limit = focus.map { zh ? "仅微调 \($0)，保留其余目标。" : "Adjust only \($0) and retain the other targets." } ?? ""
        let numeric = values.count <= 800 ? values :
            (zh ? "目标过多，请从原方案选取需要的参数。" : "Too many targets. Select parameters from the first proposal.")
        return [task, limit, String(intent.prefix(240)), numeric,
                before.summary(zh) + " → " + after.summary(zh), reasons(zh), points].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension ReviewPoint {
    func description(_ zh: Bool) -> String {
        goal.label(zh) + String(format: " (%.3f, %.3f)", x, y)
    }
}

@MainActor @Observable final class ProposalChecks {
    var points: [ReviewPoint] = []
    var revision: UInt64?
    var pending: ReviewInput?
    private var previous: (ReviewInput, ProposalReview)?

    func refinement(_ input: ReviewInput?, zh: Bool, intent: String, focus: String?) -> String? {
        guard let input, input == measured, let result else { return nil }
        previous = (input, result)
        return result.draft(zh, intent: intent, focus: focus)
    }

    func priorMetrics(_ input: ReviewInput) -> ProposalReview.Metrics? {
        guard let (source, report) = previous, source.plan.requestId != input.plan.requestId,
              source.plan.assetId == input.plan.assetId, source.plan.baseRevision == input.plan.baseRevision,
              source.points == input.points else { return nil }
        return report.after
    }
    private(set) var measured: ReviewInput?
    private(set) var result: ProposalReview?
    var failed = false

    func input(_ plan: EditPlanPayload, _ strength: Double) -> ReviewInput {
        .init(plan: plan, strength: strength, points: revision == plan.baseRevision ? points : [])
    }

    func reset() {
        points = []; revision = nil; pending = nil; previous = nil; measured = nil; result = nil; failed = false
    }

    func refresh(_ input: ReviewInput?, session: RustSession) async {
        guard !Task.isCancelled else { return }
        if let input, measured == input, result != nil { return }
        measured = nil; result = nil; failed = false
        guard let input, !input.plan.operations.isEmpty else { return }
        do {
            try await Task.sleep(for: .milliseconds(210))
            let report = try await Task.detached(priority: .utility) { try session.review(input) }.value
            try Task.checkCancellation()
            result = report
            measured = input
        } catch { if !Task.isCancelled { failed = true } }
    }

    func needsConfirmation(_ input: ReviewInput, session: RustSession) throws -> Bool {
        if measured != input || result == nil {
            result = try session.review(input)
            measured = input
        }
        if result?.confirm.isEmpty == false { pending = input; return true }
        return false
    }
}

struct ReviewSummary: View {
    let checks: ProposalChecks
    let input: ReviewInput
    let zh: Bool
    let useStrength: (Double) -> Void
    let refine: ((String?) -> Void)?
    @State private var expanded = false
    var body: some View {
        if !input.plan.operations.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if checks.measured == input, let report = checks.result {
                    let warning = report.reasons(zh)
                    DisclosureGroup(isExpanded: $expanded) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text((zh ? "当前 · " : "Current · ") + report.before.summary(zh))
                            if let prior = checks.priorMetrics(input) {
                                Text((zh ? "微调前 · " : "Prior proposal · ") + prior.summary(zh))
                            }
                            Text((zh ? "方案 · " : "Proposal · ") + report.after.summary(zh))
                            if !report.comparable {
                                Text(zh ? "构图已变，取样点不可比。" : "Framing changed. Samples are not comparable.")
                            }
                            ForEach(report.checks.indices, id: \.self) { index in
                                let sample = report.checks[index]
                                if let after = sample.after, let de = sample.deltaE {
                                    Text("\(index + 1) · " + sample.point.goal.label(zh) +
                                         String(format: "  L* %.1f → %.1f  ΔE00 %.1f", sample.before[0], after[0], de) +
                                         (sample.failed == true ? " ⚠︎" : " ✓"))
                                }
                            }
                            if let alternative = report.alternative {
                                Text((zh ? "建议 · " : "Suggested · ") + alternative.metrics.summary(zh))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                    } label: {
                        Label(warning.isEmpty ? (zh ? "本机复测 · 未见新增风险" : "Local check · No new risks") : warning,
                              systemImage: warning.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                    }
                    if let alt = report.alternative {
                        Button((zh ? "试用建议强度 " : "Try strength ") + alt.strength.formatted(.percent)) { useStrength(alt.strength) }
                            .accessibilityIdentifier("review.strength")
                    }
                    if let refine {
                        Button(zh ? "根据复测起草微调" : "Draft a refinement") { refine(nil) }
                            .accessibilityIdentifier("review.refine")
                        if !report.targets.isEmpty || !report.checks.isEmpty {
                            Menu(zh ? "指定微调目标" : "Focus the draft") {
                                ForEach(report.checks.indices, id: \.self) { i in
                                    let goal = report.checks[i].point.description(zh)
                                    Button("\(i+1) · " + goal) { refine(goal) }
                                }
                                ForEach(report.targets.keys.sorted(), id: \.self) { id in
                                    Button(id) { refine(id) }
                                }
                            }
                        }
                    }
                } else {
                    Text(checks.failed ? (zh ? "复测失败，请检查照片版本。" : "Review failed. Check the revision.")
                         : (zh ? "正在本机复测…" : "Checking locally…")).foregroundStyle(.secondary)
                }
            }
            .font(.footnote.monospacedDigit())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain).accessibilityIdentifier("review.summary")
        }
    }
}

struct ProtectionButton: View {
    let checks: ProposalChecks
    let session: RustSession
    let project: ProjectInspect
    var pins: [CGPoint] = []
    let zh: Bool
    @Binding var prompt: String
    @State private var showing = false
    @State private var points = [ReviewPoint]()
    @State private var image: CGImage?
    @State private var failed = false
    @State private var attach = false

    var body: some View {
        Button {
            points = checks.revision == project.currentRevision ? checks.points : []
            attach = false
            showing = true
        } label: {
            Image(systemName: checks.revision == project.currentRevision && !checks.points.isEmpty ? "scope" : "viewfinder")
                .frame(minWidth: 24, minHeight: 24)
                #if os(iOS)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                #endif
        }
        .accessibilityLabel(zh ? "保护点" : "Protection points")
        .help(zh ? "设置最多四个保护点" : "Mark up to four protection points")
        .accessibilityIdentifier("review.points")
        .sheet(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(zh ? "保护点" : "Protection points").font(.headline)
                    Spacer()
                    Button(zh ? "取消" : "Cancel") { showing = false }
                    Button(zh ? "完成" : "Done") {
                        checks.points = points; checks.revision = project.currentRevision
                        if attach && !points.isEmpty {
                            let text = points.map { $0.description(zh) }.joined(separator: " · ")
                            prompt += (prompt.isEmpty ? "" : "\n") + (zh ? "当前成片取样目标（左上为原点） " : "Current frame goals (top-left origin) ") + text
                        }
                        showing = false
                    }.buttonStyle(.borderedProminent)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(zh ? "点按已应用的照片，最多选 4 处。本机复测会对照此版本。" :
                              "Tap up to four areas of the committed photo. Local checks use this revision.").font(.callout)
                        if let image {
                            Image(decorative: image, scale: 1).resizable().scaledToFit()
                                .overlay { markers }
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("review.photo")
                                .frame(maxWidth: .infinity, maxHeight: 350)
                        } else if failed { Text(zh ? "无法载入当前照片" : "Cannot load current photo") }
                        else { ProgressView() }
                        if !pins.isEmpty {
                            Button(zh ? "使用画布固定取样点" : "Use pinned samples") {
                                points = pins.prefix(4).map { ReviewPoint(x: $0.x, y: $0.y, goal: .color) }
                            }
                        }
                        ForEach(points.indices, id: \.self) { i in
                            HStack {
                                Text("\(i+1)").bold()
                                Picker(zh ? "目标" : "Goal", selection: Binding(get: {
                                    points.indices.contains(i) ? points[i].goal : .color
                                }, set: { if points.indices.contains(i) { points[i].goal = $0 } })) {
                                    ForEach(ReviewPoint.Goal.allCases, id: \.rawValue) { goal in
                                        Text(goal.label(zh)).tag(goal)
                                    }
                                }.labelsHidden()
                                Spacer()
                                Button(zh ? "移除" : "Remove", systemImage: "minus.circle") {
                                    if points.indices.contains(i) { points.remove(at: i) }
                                }.labelStyle(.iconOnly)
                            }
                        }
                        Toggle(zh ? "将位置与目标加入文字草稿" : "Include positions and goals in draft", isOn: $attach)
                            .disabled(points.isEmpty)
                        Text(zh ? "仅在本机检查，不自动发送。更换版本后请重新标记。" :
                             "Checked locally. Nothing is sent automatically. Mark again after changing revisions.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            #if os(macOS)
            .frame(width: 500, height: 630)
            #endif
            .task(id: project.currentRevision) {
                let session = session, recipe = project.recipe
                image = nil; failed = false
                let value = try? await Task.detached { try session.renderPreview(recipe: recipe, maxEdge: 768) }.value
                guard !Task.isCancelled else { return }
                image = value; failed = value == nil
            }
            .onDisappear { image = nil }
        }
    }

    private var markers: some View {
        GeometryReader { geo in
            Color.clear.contentShape(Rectangle()).onTapGesture { p in
                guard points.count < 4, geo.size.width > 0, geo.size.height > 0 else { return }
                points.append(.init(x: min(1,max(0,p.x / geo.size.width)), y: min(1,max(0,p.y / geo.size.height)), goal: .color))
            }
            ForEach(points.indices, id: \.self) { i in
                Text("\(i+1)").font(.caption.bold()).foregroundStyle(.white)
                    .frame(width: 24, height: 24).background(.black, in: Circle())
                    .overlay(Circle().stroke(.white))
                    .position(x: points[i].x * geo.size.width, y: points[i].y * geo.size.height)
            }
        }
    }
}

#if os(iOS)
enum ExternalAgentBridge {}
#endif

extension ExternalAgentBridge {
    private static func sensitive(_ value: String) -> Bool {
        #if os(iOS)
        AgentAccess.looksLikeSecret(value)
        #else
        AgentInput.looksSensitive(value)
        #endif
    }

    static func readProposal(_ json: String, controls: [ControlSpec], language: AppLanguage) throws -> LearnedLook {
        struct Envelope: Decodable { let operations: [EditOperationPayload] }
        let zh = language == .zhCN
        let invalid = BridgeError.rustError(zh ? "请粘贴含 operations 的方案。每项参数只能设置或重置一次，LUT 和蒙版须已导入。"
                                               : "Paste operations with one set or reset per control. Import LUTs and masks first.")
        guard json.utf8.count <= 64 * 1024,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: Data(json.utf8)),
              !envelope.operations.isEmpty, envelope.operations.count <= controls.count else { throw invalid }
        var ids = Set<String>()
        let edits = try envelope.operations.map { op -> EditOperationPayload in
            guard ids.insert(op.controlId).inserted,
                  let spec = controls.first(where: { $0.id == op.controlId }) else { throw invalid }
            if op.op == "reset", op.value == nil { return EditOperationPayload(op: "reset", id: op.controlId) }
            guard op.op == "set", let value = op.value else { throw invalid }
            switch (spec.kind, value) {
            case ("number", .number), ("quarterTurns", .number), ("toggle", .bool), ("toggle", .number): break
            case ("curvePoints", .array(let points)):
                guard points.allSatisfy({ point in
                    if case let .array(pair) = point, pair.count == 2,
                       case .number = pair[0], case .number = pair[1] { return true }
                    return false
                }) else { throw invalid }
            case ("cropRect", .object(let rect)):
                guard Set(rect.keys) == ["x", "y", "width", "height"],
                      rect.values.allSatisfy({ if case .number = $0 { true } else { false } }) else { throw invalid }
            case ("maskRef", .object(let ref)), ("lutRef", .object(let ref)):
                guard case .string(let hash) = ref["sha256"], hash.utf8.count == 64,
                      hash.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw invalid }
                if spec.kind == "maskRef" {
                    guard Set(ref.keys).isSubset(of: ["sha256", "inverted"]) else { throw invalid }
                    if let inverted = ref["inverted"] {
                        guard case .bool = inverted else { throw invalid }
                    }
                } else {
                    guard ref.count == 2, case .number = ref["strength"] else { throw invalid }
                }
            case ("exif", .object(let fields)):
                guard !fields.isEmpty, fields.values.allSatisfy({
                    if case .string(let text) = $0 { !sensitive(text) } else { false }
                }) else { throw invalid }
            default: throw invalid
            }
            // The caller validates ranges and input compatibility using the Rust preview.
            // Discard all external prose, asset IDs, filenames, revisions and request IDs.
            return EditOperationPayload(op: "set", id: op.controlId, value: value)
        }
        let summary = zh ? "已读取外部 Agent 的 \(edits.count) 项调整，请在应用前逐项核对。"
                         : "Review \(edits.count) external adjustments before applying."
        return LearnedLook(operations: edits, summary: summary, warnings: [], errorBefore: nil, errorAfter: nil)
    }
}
