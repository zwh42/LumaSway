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

    @AppStorage("photography.personal.v1") private var saved = Data()
    @State private var editing = false
    @State private var title = ""
    @State private var instructions = ""
    @State private var editingID: String?
    private var personal: [PhotoSkill] {
        (try? JSONDecoder().decode([PhotoSkill].self, from: saved)) ?? []
    }
    private var allSkills: [PhotoSkill] { skills + personal }
    private var sensitive: Bool {
        #if os(iOS)
        AgentAccess.looksLikeSecret(title + "\n" + instructions)
        #else
        AgentInput.looksSensitive(title + "\n" + instructions)
        #endif
    }
    private var zh: Bool { language == .zhCN }
    private var current: PhotoSkill? { allSkills.first { $0.remainder(in: prompt) != nil } }
    private var notes: String { current?.remainder(in: prompt) ?? prompt }
    private var selection: PhotoSkill? { allSkills.first { $0.id == choice } }

    var body: some View {
        Button {
            choice = current?.id ?? skills.first?.id ?? ""
            showing = true
        } label: {
            let name = current?.title.text(for: language) ?? (zh ? "摄影技能" : "Photo skills")
            let symbol = current?.symbol ?? "wand.and.stars"
            #if os(iOS)
            ViewThatFits(in: .horizontal) {
                Text(name).font(.subheadline.weight(.medium)).fixedSize()
                Image(systemName: symbol).font(.system(size: 21))
            }
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
            .background(.primary.opacity(0.055), in: .rect(cornerRadius: 13))
            .contentShape(Rectangle())
            .accessibilityLabel(name)
            .accessibilityHint(zh ? "切换或移除摄影技能" : "Change or remove the photo skill")
            #else
            Label(name, systemImage: symbol).font(.callout).lineLimit(1).contentShape(Rectangle())
            #endif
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
                        ForEach(allSkills) { skill in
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
                        Button(zh ? "新建个人技能" : "New personal skill", systemImage: "plus") {
                            title = ""; instructions = ""; editingID = nil; editing = true
                        }
                        .accessibilityIdentifier("agent.skill.new")
                        if let selection, personal.contains(where: { $0.id == selection.id }) {
                            HStack {
                                Button(zh ? "编辑" : "Edit") {
                                    editingID = selection.id; title = selection.title.en
                                    instructions = selection.prompt.en; editing = true
                                }
                                Button(zh ? "移除个人技能" : "Remove personal skill") {
                                    saved = (try? JSONEncoder().encode(personal.filter { $0.id != selection.id })) ?? saved
                                    choice = skills.first?.id ?? ""
                                }
                            }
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
            .sheet(isPresented: $editing) { personalEditor }
            .padding(20)
            #if os(macOS)
            .frame(width: 440, height: 590)
            #else
            .presentationDetents([.large])
            #endif
        }
    }

    private var personalEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(zh ? "个人摄影技能" : "Personal photo skill").font(.headline)
            TextField(zh ? "名称" : "Name", text: $title).textFieldStyle(.roundedBorder)
            Text(zh ? "输入或粘贴文字，写明想要的效果、保护对象与复核方法。仅存本机，不会自动执行。" :
                 "Enter or paste the look, what to protect and how to check it. Stored locally as text. Never runs automatically.")
                .font(.callout)
            TextEditor(text: $instructions).frame(minHeight: 125)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.4)))
            if sensitive { Text(zh ? "请移除密钥或令牌。" : "Remove credentials before saving.") }
            HStack {
                Text("\(instructions.count)/1500").font(.caption)
                Spacer()
                Button(zh ? "取消" : "Cancel") { editing = false }
                Button(zh ? "保存" : "Save") {
                    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let body = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                    let item = PhotoSkill(id: editingID ?? UUID().uuidString, title: .init(en: name, zhCn: name),
                                          prompt: .init(en: body, zhCn: body), reference: "")
                    var items = personal.filter { $0.id != item.id }
                    items.append(item)
                    guard let encoded = try? JSONEncoder().encode(items) else { return }
                    saved = encoded; choice = item.id; editing = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 60 ||
                          instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          instructions.count > 1500 || sensitive || instructions.utf8.contains(0))
            }
        }
        .padding()
        #if os(macOS)
        .frame(width: 420, height: 340)
        #endif
    }
}
