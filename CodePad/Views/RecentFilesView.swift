import SwiftUI

/// Sheet "Recent" (v1.8, Ctrl+R / Cmd+R) — file yang terakhir dibuka
/// (maks 10, dari FileStore.recentFiles) + folder Recent (maks 5,
/// dari FileStore.recentFolders). Tap baris = buka, lalu sheet tutup.
/// "Bersihkan" menghapus kedua daftar (UserDefaults ikut terhapus).
/// Bukan Command Palette — sheet khusus supaya daftar Recent selalu
/// terlihat tanpa mengetik apa pun (ala VS Code Ctrl+R).
struct RecentFilesView: View {
    @EnvironmentObject private var fileStore: FileStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("File Terakhir")) {
                    if fileStore.recentFiles.isEmpty {
                        Text("Belum ada file yang dibuka.")
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                    } else {
                        ForEach(fileStore.recentFiles) { recent in
                            Button {
                                let item = FileItem(url: URL(fileURLWithPath: recent.path),
                                                    name: recent.name,
                                                    isDirectory: false, children: nil)
                                fileStore.openFile(item)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: FileIcon.symbolName(forFileName: recent.name))
                                        .foregroundColor(FileIcon.color(forFileName: recent.name))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(recent.name).font(.system(size: 14))
                                        Text(recent.path)
                                            .font(.system(size: 11))
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
                Section(header: Text("Folder Terakhir")) {
                    if fileStore.recentFolders.isEmpty {
                        Text("Belum ada folder yang dibuka.")
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                    } else {
                        ForEach(fileStore.recentFolders) { recent in
                            Button {
                                if fileStore.openRecentFolder(recent) {
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "folder.fill").foregroundColor(.yellow)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(recent.name).font(.system(size: 14))
                                        Text(recent.path)
                                            .font(.system(size: 11))
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Recent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Bersihkan") { fileStore.clearRecent() }
                        .disabled(fileStore.recentFiles.isEmpty && fileStore.recentFolders.isEmpty)
                }
            }
        }
    }
}

extension Notification.Name {
    /// Buka sheet Recent (v1.8, Ctrl+R / Cmd+R): ContentView yang
    /// mendengarkan dan menampilkan RecentFilesView. Didefinisikan
    /// sekali di sini.
    static let showRecent = Notification.Name("CodePad.showRecent")
}
