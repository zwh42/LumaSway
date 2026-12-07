import SwiftUI

struct WelcomeView: View {
    @Bindable var vm: EditorViewModel
    let isDropTargeted: Bool
    private static let photo = Bundle.main.url(forResource: "rainy-street", withExtension: "jpg")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 24) {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(StudioStyle.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("LumaSway")
                            .font(.system(size: 54, weight: .regular, design: .serif))
                            .tracking(-2)
                        Text(vm.strings.darkroomTitle)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    Text(vm.strings.welcomeSubtitle)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 12) {
                        Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") {
                            vm.openPhotoPanel()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)

                        Button(vm.strings.openProject, systemImage: "folder") {
                            vm.openProjectPanel()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.large)
                    }
                }
                .padding(.horizontal, max(32, geometry.size.width * 0.05))
                .frame(width: geometry.size.width * 0.43, height: geometry.size.height, alignment: .leading)
                .background(StudioSurface())

                ZStack(alignment: .bottomLeading) {
                    if let photo = Self.photo {
                        Image(nsImage: photo)
                            .resizable()
                            .scaledToFill()
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 80, weight: .ultraLight))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: geometry.size.width * 0.57, height: geometry.size.height)
                .clipped()
                .overlay(alignment: .bottom) {
                    Button(action: vm.loadBuiltInDemo) {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(vm.strings.loadDemo).font(.subheadline)
                                if Self.photo != nil {
                                    Text(vm.strings.demoTitle).font(StudioStyle.heading)
                                }
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right.circle")
                                .font(.system(size: 26, weight: .light))
                        }
                        .padding(.vertical, 14)
                        .padding(.horizontal, 20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)) }
                        .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .padding(24)
                }
            }
            .overlay {
                if isDropTargeted {
                    Rectangle().strokeBorder(StudioStyle.tint, lineWidth: 3)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}
