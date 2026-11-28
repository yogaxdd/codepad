import SwiftUI

/// TODO Highlighter (v1.0) — daftar TODO / FIXME di folder aktif.
/// Cari lewat SearchService (regex "TODO|FIXME", batas & skip sama seperti
/// Code Search: maks 200 match, skip .git/node_modules/biner/>1MB).
/// Tap hasil → buka file di barisnya (FileStore.openFileAtLine) lalu dismiss.
/// Menerima FileStore lewat @EnvironmentObject — sama seperti SearchPanelView
/// di SidebarView; sheet dari ExtensionsView mewarisi environment ini.
/// Tidak crash kalau root tidak bisa dibaca: SearchService mengembalikan
/// daftar kosong dan view menampilkan pesan "tidak ada TODO".
struct TodoView: View {
    @EnvironmentObject private var fileStore: FileStore
    @Environment(\.dismiss) private var dismiss
    @State private var results: [SearchService.FileResults] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var message: String?

    private var totalMatches: Int { results.reduce(0) { $0 + $1.matches.count } }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("TODO & FIXME di \(fileStore.rootName)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    Button("Refresh") { runSearch() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.blue)
                        .buttonStyle(.plain)
                        .disabled(isSearching)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                Divider().background(Color(white: 0.2))

                if isSearching {
                    HStack {
                        ProgressView().scaleEffect(0.8)
                        Text("Mencari TODO…").font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    }
                    .padding(12)
                } else if let msg = message {
                    Text(msg)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                        .padding(12)
                } else if hasSearched && results.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 28)).foregroundColor(.green)
                        Text("Tidak ada TODO atau FIXME di folder ini.")
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        Text("Bersih! Tulis // TODO: ... di kode kalau ada yang mau ditandai.")
                            .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    }
                    .padding(16)
                } else {
                    Text("\(totalMatches) TODO/FIXME di \(results.count) file")
                        .font(.system(size: 11))
                        .foregroundColor(Color(white: 0.55))
                        .padding(.horizontal, 12).padding(.top, 8)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(results) { group in
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "doc.text").font(.system(size: 11)).foregroundColor(.blue)
                                        Text(group.fileName)
                                            .font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                                        Text("\(group.matches.count)")
                                            .font(.system(size: 11)).foregroundColor(Color(white: 0.55))
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    Text(group.relativePath)
                                        .font(.system(size: 10)).foregroundColor(Color(white: 0.45))
                                        .padding(.horizontal, 10).padding(.bottom, 2)
                                    ForEach(group.matches) { match in
                                        Button {
                                            openResult(match)
                                        } label: {
                                            HStack(spacing: 6) {
                                                Text("\(match.line)")
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundColor(.blue)
                                                    .frame(width: 28, alignment: .trailing)
                                                Text(match.lineText.isEmpty ? "(baris kosong)" : match.lineText)
                                                    .font(.system(size: 12))
                                                    .foregroundColor(.white)
                                                    .lineLimit(1)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.horizontal, 10).padding(.vertical, 3)
                                    }
                                }
                                Divider().background(Color(white: 0.15))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Spacer()
            }
            .background(Color(hex: 0x252526))
            .navigationTitle("TODO")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
            .onAppear { if !hasSearched { runSearch() } }
        }
    }

    private func runSearch() {
        let root = fileStore.rootURL
        isSearching = true
        message = nil
        Task.detached(priority: .userInitiated) {
            do {
                let found = try SearchService.search(
                    root: root,
                    query: "TODO|FIXME",
                    options: SearchService.Options(useRegex: true))
                await MainActor.run {
                    self.results = found
                    self.hasSearched = true
                    self.isSearching = false
                }
            } catch {
                // Folder tidak bisa dibaca / regex gagal: jangan crash,
                // tampilkan pesan dan daftar kosong.
                await MainActor.run {
                    self.results = []
                    self.hasSearched = true
                    self.isSearching = false
                    self.message = error.localizedDescription
                }
            }
        }
    }

    private func openResult(_ match: SearchService.Match) {
        let item = FileItem(url: match.fileURL, name: match.fileName,
                            isDirectory: false, children: nil)
        fileStore.openFileAtLine(item, line: match.line)
        dismiss()
    }
}
