import SwiftUI

public enum FilmLook: String, CaseIterable, Sendable {
    case provia, classicChrome = "classic-chrome", velvia, acros

    var title: String {
        switch self {
        case .provia: "Provia Std"
        case .classicChrome: "Classic Chrome"
        case .velvia: "Velvia Vivid v2"
        case .acros: "Acros"
        }
    }
}

struct FilmChooser: View {
    let zh: Bool
    let preview: (FilmLook) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Menu {
                ForEach(FilmLook.allCases, id: \.self) { film in
                    Button(film.title) { preview(film) }
                }
            } label: {
                Label(zh ? "内置胶片 · FilmSim" : "Built-in film · FilmSim", systemImage: "film")
            }
            .accessibilityIdentifier("film.builtin")
            Text("Sébastien Guyader · CC0 1.0").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ClockAlignmentButton: View {
    let items: [IngestPhotoItem]
    let zh: Bool
    let apply: ([String]) -> Void
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Label(zh ? "双机校时" : "Align cameras", systemImage: "clock.arrow.2.circlepath")
        }
        .accessibilityIdentifier("review.clocks")
        .sheet(isPresented: $showing) {
            ClockAlignmentSheet(items: items, zh: zh, apply: apply)
        }
    }
}

private struct ClockAlignmentSheet: View {
    let items: [IngestPhotoItem]
    let zh: Bool
    let apply: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var fixed: String?
    @State private var moving: String?
    @State private var search = ""

    private func camera(_ item: IngestPhotoItem) -> String {
        (item.metadata.cameraMake ?? "") + " " + (item.metadata.cameraModel ?? "")
    }

    private func original(_ item: IngestPhotoItem) -> Int64 {
        (item.metadata.captureEpochMs ?? 0) &- (item.metadata.clockOffsetMs ?? 0)
    }

    private func seconds(_ ms: Int64) -> String {
        String(format: "%+.3f s", Double(ms) / 1000)
    }

    var body: some View {
        let eligible = items.filter {
            $0.metadata.timeSource.hasPrefix("exif-") && $0.metadata.captureEpochMs != nil &&
                !($0.metadata.cameraModel ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        }
        let reference = eligible.first { $0.id == fixed }
        let target = eligible.first { $0.id == moving }
        let available = Set(eligible.map(camera)).count > 1
        VStack(alignment: .leading, spacing: 12) {
            Text(zh ? "双机校时" : "Align camera clocks").font(.title2.bold())
            Text(zh ? "选两张同一时刻拍的照片。按厂商和机型校正第二台的选片时间，不改 EXIF。同型号机身无法区分。"
                    : "Pick two photos taken at the same instant. Adjust the second make and model for review only. EXIF stays unchanged. Identical models cannot be separated.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let adjusted = items.first(where: { $0.metadata.clockOffsetMs != nil }) {
                Button((zh ? "恢复原时间 · " : "Reset alignment · ") + camera(adjusted) + " " + seconds(adjusted.metadata.clockOffsetMs ?? 0)) {
                    apply([])
                    dismiss()
                }
            }
            if available {
                if let reference {
                    Button("A · " + reference.displayName + (zh ? "  重新选择" : "  Change")) {
                        fixed = nil
                        moving = nil
                        search = ""
                    }
                }
                TextField(zh ? "搜索文件名或机型" : "Filter by filename or camera", text: $search)
                    .textFieldStyle(.roundedBorder)
                Text(reference == nil ? (zh ? "A · 基准照片" : "A · Reference photo") :
                        (zh ? "B · 待校时照片" : "B · Camera to adjust")).font(.headline)
                List(eligible.filter { item in
                    (reference.map { camera(item) != camera($0) } ?? true) &&
                    (search.isEmpty || (item.displayName + " " + camera(item)).localizedCaseInsensitiveContains(search))
                }) { item in
                    Button {
                        if fixed == nil { fixed = item.id; search = "" } else { moving = item.id }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.displayName).lineLimit(1)
                                Text((item.metadata.cameraModel ?? "") + " · " + (item.metadata.captureTimeIso ?? ""))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item.id == moving { Image(systemName: "checkmark") }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if let reference, let target {
                    Text(target.displayName + " · " + seconds(original(reference) &- original(target)))
                        .font(.body.monospacedDigit())
                }
            } else {
                Text(zh ? "需要两种机型及各自的 EXIF 拍摄时间。" : "Two different models with EXIF capture times are required.")
                Spacer()
            }
            HStack {
                Button(zh ? "取消" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(zh ? "对齐并重新分组" : "Align and regroup") {
                    guard let fixed, let moving else { return }
                    apply([fixed, moving])
                    dismiss()
                }.disabled(reference == nil || target == nil).buttonStyle(.borderedProminent)
            }
        }
        .padding()
        #if os(macOS)
        .frame(width: 500, height: 530)
        #endif
    }
}
