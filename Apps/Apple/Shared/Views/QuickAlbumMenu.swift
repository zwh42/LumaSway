import SwiftUI

struct QuickAlbumMenu: View {
    let albums: QuickAlbums
    let zh: Bool
    let changed: () -> Void
    @State private var editing = false
    @State private var renaming = false
    @State private var removing = false
    @State private var name = ""

    var body: some View {
        Menu {
            Section(zh ? "收藏到" : "Collect in") {
                ForEach(albums.albums) { album in
                    Button {
                        albums.select(album.id)
                        changed()
                    } label: {
                        if album.id == albums.target.id {
                            Label(album.title(zh), systemImage: "checkmark")
                        } else { Text(verbatim: album.title(zh)) }
                    }
                }
            }
            Button(zh ? "新建相册…" : "New Album…", systemImage: "plus") {
                name = ""
                renaming = false
                editing = true
            }
            Button(zh ? "重命名…" : "Rename…", systemImage: "pencil") {
                name = albums.target.title(zh)
                renaming = true
                editing = true
            }
            if albums.albums.count > 1 {
                Button(zh ? "移除相册…" : "Remove Album…", systemImage: "minus.circle", role: .destructive) {
                    removing = true
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 24, minHeight: 24)
                #if os(iOS)
                .frame(width: 44, height: 44)
                #endif
        }
        #if os(macOS)
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        #endif
        .accessibilityLabel(zh ? "选择快速收藏相册" : "Choose Quick Collection")
        .accessibilityIdentifier("quick.albums")
        .alert(renaming ? (zh ? "重命名相册" : "Rename Album") : (zh ? "新建收藏相册" : "New Collection"),
               isPresented: $editing) {
            TextField(zh ? "相册名称" : "Album name", text: $name)
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
            Button(zh ? "保存" : "Save") {
                albums.nameAlbum(name, renaming: renaming)
                changed()
            }.disabled(!albums.validName(name, renaming: renaming))
        } message: {
            Text(zh ? "仅保存在本机。名称不能重复，限 48 个字符。" :
                    "Stored on this device. Use a unique name up to 48 characters.")
        }
        .confirmationDialog(zh ? "移除「\(albums.target.title(zh))」？" : "Remove “\(albums.target.title(zh))”?",
                            isPresented: $removing, titleVisibility: .visible) {
            Button(zh ? "移除相册" : "Remove Album", role: .destructive) {
                albums.deleteTarget()
                changed()
            }
        } message: {
            Text(zh ? "仅移除这个收藏列表，照片和编辑项目都会保留。" :
                    "Only this list will be removed. Photos and edits stay intact.")
        }
    }
}
