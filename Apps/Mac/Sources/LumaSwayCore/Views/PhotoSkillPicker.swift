import SwiftUI

struct PhotoSkill: Codable, Identifiable, Sendable {
    let id: String
    let title: LocalizedText
    let prompt: LocalizedText
    let reference: String

    // Only replace an intact template. Edited text always belongs to the user.
    func remainder(in draft: String) -> String? {
        for body in [prompt.en, prompt.zhCn] {
            if draft == body { return "" }
            if draft.hasPrefix(body + "\n") { return String(draft.dropFirst(body.count + 1)) }
        }
        return nil
    }

    func inserting(into notes: String, language: AppLanguage) -> String {
        prompt.text(for: language) + (notes.isEmpty ? "" : "\n" + notes)
    }

    var symbol: String {
        switch id {
        case "tone": "circle.lefthalf.filled"
        case "palette": "paintpalette"
        case "match": "rectangle.on.rectangle"
        case "skin": "person.crop.circle"
        case "series": "photo.stack"
        default: "magnifyingglass"
        }
    }
}

/// The visible draft is the entire selection state. Sending still uses the
/// normal consent and preview path, with no hidden instructions or attachments.
struct PhotoSkillPicker: View {
    let skills: [PhotoSkill]
    let language: AppLanguage
    @Binding var prompt: String
    let hasReference: Bool
    var connected = true
    @State private var showing = false
    @State private var choice = ""

    private var zh: Bool { language == .zhCN }
    private var current: PhotoSkill? { skills.first { $0.remainder(in: prompt) != nil } }
    private var notes: String { current?.remainder(in: prompt) ?? prompt }
    private var selection: PhotoSkill? { skills.first { $0.id == choice } }

    var body: some View {
        Button {
            choice = current?.id ?? skills.first?.id ?? ""
            showing = true
        } label: {
            Label(current?.title.text(for: language) ?? (zh ? "摄影技能" : "Photo skills"),
                  systemImage: current?.symbol ?? "wand.and.stars")
                .font(.callout)
                .lineLimit(1)
                #if os(iOS)
                .labelStyle(.titleOnly)
                .accessibilityHint(zh ? "切换或移除摄影技能" : "Change or remove the photo skill")
                .font(.subheadline.weight(.medium))
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.primary.opacity(0.055), in: .rect(cornerRadius: 13))
                #endif
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("agent.skills")
        .help(zh ? "选择摄影任务并预览提示词" : "Choose a photo task and review its prompt")
        .sheet(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(zh ? "摄影技能" : "Photo skills").font(.headline)
                    Spacer()
                    Button(zh ? "取消" : "Cancel") { showing = false }
                        .keyboardShortcut(.cancelAction)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(zh ? "选择一项查看步骤。加入草稿后可编辑，确认发送前不会调用模型。" :
                            "Choose a task to review its steps. Edit the draft before sending. This does not contact a model.")
                            .font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 4)
                        ForEach(skills) { skill in
                            Button {
                                choice = skill.id
                            } label: {
                                HStack {
                                    Image(systemName: skill.symbol).frame(width: 26)
                                    Text(skill.title.text(for: language))
                                    Spacer()
                                    if choice == skill.id { Image(systemName: "checkmark") }
                                }
                                .padding(.horizontal, 10).frame(minHeight: 44)
                                .background(.primary.opacity(choice == skill.id ? 0.09 : 0), in: .rect(cornerRadius: 10))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(choice == skill.id ? .isSelected : [])
                            .accessibilityIdentifier("agent.skill." + skill.id)
                        }
                        Divider().padding(.vertical, 6)
                        if let selection {
                            Text(zh ? "将加入草稿" : "Draft preview").font(.headline)
                            Text(selection.prompt.text(for: language)).fixedSize(horizontal: false, vertical: true)
                            if selection.id == "match" && !hasReference {
                                Label(zh ? "下一步选择参考成片。可在本机对色，或使用支持图片的模型。" :
                                        "Choose a reference next. Match locally or use a vision model.",
                                      systemImage: "photo.badge.plus")
                                    .font(.callout)
                            }
                            if !connected {
                                Text(zh ? "可先保存草稿。接入模型后，在输入框核对并发送。" :
                                    "You can prepare a draft now. Connect a model to review and send it.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            if !notes.isEmpty {
                                Text(zh ? "保留你的补充要求" : "Your notes will be kept").font(.subheadline.bold())
                                Text(notes).font(.callout)
                            }
                            if let url = URL(string: selection.reference), url.scheme == "https" {
                                Link(zh ? "查看工作流参考 ↗" : "Workflow reference ↗", destination: url).font(.callout)
                            }
                            if selection.inserting(into: notes, language: language).count > 2000 {
                                Text(zh ? "超过 2000 字，请先缩短草稿。" : "Shorten your draft to fit 2,000 characters.")
                                    .font(.callout)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    if current != nil {
                        Button(zh ? "移除技能" : "Remove skill") { prompt = notes; showing = false }
                            .accessibilityIdentifier("agent.skill.remove")
                    }
                    Spacer()
                    if let selection {
                        let draft = selection.inserting(into: notes, language: language)
                        Button(zh ? "加入草稿" : "Add to draft") { prompt = draft; showing = false }
                            .buttonStyle(.borderedProminent)
                            .disabled(draft.count > 2000)
                            .accessibilityIdentifier("agent.skill.insert")
                    }
                }
            }
            .padding(20)
            #if os(macOS)
            .frame(width: 440, height: 590)
            #else
            .presentationDetents([.large])
            #endif
        }
    }
}
