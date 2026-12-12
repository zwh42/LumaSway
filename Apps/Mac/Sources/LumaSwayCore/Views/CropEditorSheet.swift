import SwiftUI

struct CropEditorSheet: View {
    let vm: EditorViewModel
    let editor: CropEditSession
    @Environment(\.dismiss) private var dismiss
    @State private var recipe: EditRecipe
    @State private var aspect: CropAspect
    @State private var guide: CompositionGuide = .automatic
    @State private var preview: CGImage?
    @State private var previewRotation: UInt16?
    @State private var failure: String?

    init(vm: EditorViewModel, editor: CropEditSession) {
        self.vm = vm
        self.editor = editor
        let recipe = editor.project.recipe
        _recipe = State(initialValue: recipe)
        let size = editor.sourceSize(for: recipe.geometryRotate90)
        let frame = recipe.geometryCrop.frame(in: size)
        let matched = CropAspect.allCases.first { choice in
            guard choice != .original, let r = choice.ratio(in: size) else { return false }
            return abs(frame.width / frame.height - r) < 1e-7
        }
        _aspect = State(initialValue: recipe.geometryCrop == .identity ? .free : (matched ?? .free))
    }

    private var zh: Bool { vm.language == .zhCN }
    private var source: CGSize { editor.sourceSize(for: recipe.geometryRotate90) }
    private var frame: CGRect { recipe.geometryCrop.frame(in: source) }
    private var ratio: CGFloat { frame.width / frame.height }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(vm.strings.sectionGeometry, systemImage: "crop.rotate").font(.headline)
                Spacer()
                Text(verbatim: "\(max(1, Int(frame.width.rounded()))) × \(max(1, Int(frame.height.rounded()))) px")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            ZStack {
                Color(white: 0.08)
                if let preview, previewRotation == recipe.geometryRotate90 {
                    CropCanvas(image: preview, source: source, rect: $recipe.geometryCrop,
                               lockedRatio: aspect.ratio(in: source), guide: guide, language: vm.language)
                        .padding(12)
                } else if failure == nil {
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 6) {
                ForEach(CropAspect.primary, id: \.self) { choice in
                    Button(choice.label(vm.language)) { select(choice) }
                        .buttonStyle(.bordered)
                        .tint(aspect == choice ? StudioStyle.tint : .secondary)
                        .overlay {
                            if aspect == choice {
                                RoundedRectangle(cornerRadius: 5).strokeBorder(StudioStyle.tint, lineWidth: 1.5)
                                    .allowsHitTesting(false)
                            }
                        }
                        .accessibilityAddTraits(aspect == choice ? .isSelected : [])
                }
                let other = !CropAspect.primary.contains(aspect)
                Menu(other ? aspect.rawValue : (zh ? "更多" : "More")) {
                    ForEach(CropAspect.allCases.filter { !CropAspect.primary.contains($0) }, id: \.self) { choice in
                        Button(choice.rawValue) { select(choice) }
                    }
                }
                .fixedSize()
                Spacer()
                Button(zh ? "切换横竖幅" : "Swap aspect", systemImage: "rectangle.2.swap") { select(aspect.swapped) }
                    .labelStyle(.iconOnly).disabled(aspect == aspect.swapped)
                    .help(zh ? "切换裁框横竖幅" : "Swap landscape and portrait framing")
            }
            HStack {
                Button(vm.strings.rotateLeft, systemImage: "rotate.left") { rotate(clockwise: false) }
                Button(vm.strings.rotateRight, systemImage: "rotate.right") { rotate(clockwise: true) }
                Spacer()
                Picker(selection: $guide) {
                    ForEach(CompositionGuide.allCases, id: \.self) { option in
                        Label(option.label(vm.language), systemImage: option.symbol).tag(option)
                    }
                } label: {
                    Label(zh ? "构图辅助" : "Guide", systemImage: "grid")
                }
                .fixedSize()
            }
            Label(failure ?? guide.tip(aspect: ratio, language: vm.language),
                  systemImage: failure == nil ? "info.circle" : "exclamationmark.triangle")
                .font(.callout).foregroundStyle(failure == nil ? Color.secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            HStack {
                Button(zh ? "重置裁框" : "Reset crop", systemImage: "arrow.counterclockwise") {
                    recipe.geometryCrop = .identity
                    aspect = .free
                }
                Spacer()
                Button(zh ? "取消" : "Cancel", systemImage: "xmark") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(zh ? "完成" : "Done", systemImage: "checkmark") {
                    do {
                        try vm.commitCrop(recipe, editor: editor)
                        dismiss()
                    } catch { failure = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(previewRotation != recipe.geometryRotate90)
            }
        }
        .padding(18)
        .tint(StudioStyle.tint)
        .frame(width: 730, height: min(640, (NSScreen.main?.visibleFrame.height ?? 800) - 80))
        .task(id: recipe.geometryRotate90) {
            let current = recipe
            failure = nil
            do {
                let image = try await editor.preview(recipe: current)
                guard !Task.isCancelled else { return }
                preview = image
                previewRotation = current.geometryRotate90
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    private func select(_ choice: CropAspect) {
        aspect = choice
        if let r = choice.ratio(in: source) {
            recipe.geometryCrop = recipe.geometryCrop.fitted(to: r, in: source)
        }
    }

    private func rotate(clockwise: Bool) {
        recipe.rotateCrop(clockwise: clockwise)
        aspect = aspect.swapped
    }
}
