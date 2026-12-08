import SwiftUI

/// Kolom kanan Split Editor (v1.5) — HEADLINE v1.5.
/// Aturan keamanan (jebakan v1.0 yang sengaja dihindari): kolom kanan
/// HANYA menampilkan tab yang BERBEDA dari tab aktif kiri. Dua WKWebView
/// untuk tab yang SAMA bisa saling menimpa konten — itu sebabnya split
/// editor di-skip di v1.0. Di sini tiap kolom punya WKWebView sendiri
/// (satu per tab, via `.id(tab.id)`) dan tidak pernah berbagi tab.
/// - Kolom kanan punya tab bar mini sendiri (daftar tab terbuka).
/// - Tap tab yang sedang aktif di kiri → ditolak + pesan singkat.
/// - Tab kanan ditutup / tab kiri pindah ke file yang sama → kanan
///   otomatis pindah ke tab terbuka lain (atau state kosong).
/// - Gambar tidak di-split (ImagePreviewView milik EditorView, private)
///   → pesan jujur, bukan preview palsu.
/// - Format / Find / Go to Line hanya di kolom kiri (aktif); kolom kanan
///   murni edit + save (auto-save jalan lewat updateTabContent).
struct SplitEditorView: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared
    @Binding var splitTabID: UUID?
    var onClose: () -> Void

    /// Pesan singkat saat user mencoba membuka file kiri di kanan.
    @State private var sameFileMessage: String?

    private var splitTab: EditorTab? {
        guard let id = splitTabID else { return nil }
        return fileStore.openTabs.first(where: { $0.id == id })
    }

    var body: some View {
        VStack(spacing: 0) {
            miniTabBar
            Divider().background(Color(white: 0.15))
            splitContent
        }
        .background(editorSettings.uiTheme.editorBackground)
        .onAppear { reconcileSplitTab() }
        .onChange(of: fileStore.activeTabID) { _, _ in reconcileSplitTab() }
        .onChange(of: fileStore.openTabs.map(\.id)) { _, _ in reconcileSplitTab() }
    }

    // MARK: - Tab bar mini (kolom kanan)

    private var miniTabBar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(fileStore.openTabs) { tab in
                        SplitTabChip(
                            tab: tab,
                            isSplit: tab.id == splitTabID,
                            isLeftActive: tab.id == fileStore.activeTabID,
                            onTap: { selectSplitTab(tab) }
                        )
                    }
                    if fileStore.openTabs.isEmpty {
                        Text("Tidak ada file terbuka.")
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.55))
                            .padding(.horizontal, 12)
                            .frame(height: 35)
                    }
                }
            }
            if let msg = sameFileMessage {
                Text(msg)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.orange)
                    .lineLimit(1)
                    .padding(.trailing, 4)
            }
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.6))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
            .help("Tutup split editor")
        }
        .frame(height: 35)
        .background(editorSettings.uiTheme.sidebarBackground)
    }

    // MARK: - Konten kolom kanan

    private var splitContent: some View {
        Group {
            if let tab = splitTab {
                if tab.isImage {
                    VStack(spacing: 8) {
                        Image(systemName: "photo").font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                        Text("Preview gambar tidak didukung di kolom split.")
                            .font(.system(size: 13)).foregroundColor(.white)
                        Text("Buka \(tab.title) di kolom kiri untuk melihat gambarnya.")
                            .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(editorSettings.uiTheme.editorBackground)
                } else if tab.isVideo {
                    // v1.8: sama seperti gambar — video tidak diputar di
                    // kolom split (satu AVPlayer aktif cukup); buka di kiri.
                    VStack(spacing: 8) {
                        Image(systemName: "film").font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                        Text("Preview video tidak didukung di kolom split.")
                            .font(.system(size: 13)).foregroundColor(.white)
                        Text("Buka \(tab.title) di kolom kiri untuk memutar videonya.")
                            .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(editorSettings.uiTheme.editorBackground)
                } else {
                    MonacoWebView(
                        text: Binding(
                            get: { tab.content },
                            set: { _ in }
                        ),
                        language: tab.language,
                        onTextChange: { newText in
                            fileStore.updateTabContent(id: tab.id, text: newText)
                        },
                        onCursorChange: { line, col in
                            guard var t = fileStore.openTabs.first(where: { $0.id == tab.id }) else { return }
                            t.cursorLine = line; t.cursorColumn = col
                            if let idx = fileStore.openTabs.firstIndex(where: { $0.id == tab.id }) {
                                fileStore.openTabs[idx] = t
                            }
                        }
                    )
                    .id(tab.id)
                    .background(editorSettings.uiTheme.editorBackground)
                }
            } else {
                // State kosong: tidak ada tab lain untuk di-split.
                VStack(spacing: 12) {
                    Image(systemName: "sidebar.squares.right")
                        .font(.system(size: 40)).foregroundColor(Color(white: 0.3))
                    Text("Buka file lain untuk split")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Kolom kanan hanya menampilkan file yang berbeda dari kolom kiri.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                        .multilineTextAlignment(.center)
                    Button {
                        NotificationCenter.default.post(name: .openSingleFilePicker, object: nil)
                    } label: {
                        Text("Buka File…")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(editorSettings.uiTheme.accentColor)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(editorSettings.uiTheme.editorBackground)
                .padding()
            }
        }
    }

    // MARK: - Logika pemilihan tab kanan

    /// Pilih tab untuk kolom kanan. Tab yang sedang aktif di kiri
    /// DITOLAK (dua kolom tidak boleh menampilkan file yang sama).
    private func selectSplitTab(_ tab: EditorTab) {
        if tab.id == fileStore.activeTabID {
            sameFileMessage = "File ini sudah terbuka di kiri"
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if sameFileMessage != nil { sameFileMessage = nil }
            }
            return
        }
        sameFileMessage = nil
        splitTabID = tab.id
    }

    /// Jaga aturan "kanan ≠ kiri" setiap kali tab berubah: kalau tab
    /// kanan hilang / sama dengan tab kiri, pindah ke tab terbuka lain
    /// yang bukan tab kiri (atau nil → state kosong).
    private func reconcileSplitTab() {
        let leftID = fileStore.activeTabID
        if let id = splitTabID, id != leftID,
           fileStore.openTabs.contains(where: { $0.id == id }) {
            return
        }
        splitTabID = fileStore.openTabs.first(where: { $0.id != leftID })?.id
    }
}

/// Satu chip tab di tab bar mini kolom kanan. Tab yang sedang aktif di
/// kolom KIRI ditampilkan redup + tidak bisa dipilih (tap = pesan).
private struct SplitTabChip: View {
    @ObservedObject private var editorSettings = EditorSettings.shared
    let tab: EditorTab
    let isSplit: Bool
    let isLeftActive: Bool
    var onTap: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            // v1.6: warna ikon per tipe file.
            Image(systemName: tab.file.iconName).font(.system(size: 11)).foregroundColor(tab.file.iconColor)
            Text(tab.title).font(.system(size: 12)).foregroundColor(.white).lineLimit(1)
            if tab.isDirty {
                Circle().fill(Color.white).frame(width: 8, height: 8)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 35)
        .background(isSplit ? editorSettings.uiTheme.tabActiveBackground : editorSettings.uiTheme.tabBackground)
        .opacity(isLeftActive ? 0.45 : 1.0)
        .onTapGesture { onTap() }
        .help(isLeftActive ? "\(tab.title) sudah terbuka di kolom kiri" : tab.title)
    }
}

extension Notification.Name {
    /// Toggle Split Editor (v1.5): ContentView membuka/menutup kolom kanan.
    /// Dipakai tombol Split di tab bar EditorView + Command Palette.
    static let toggleSplitEditor = Notification.Name("CodePad.toggleSplitEditor")
    /// Buka SingleFilePicker (v1.5): SidebarView menampilkan sheet
    /// "Open File…" — dipakai tombol "Buka File" di state kosong split.
    static let openSingleFilePicker = Notification.Name("CodePad.openSingleFilePicker")
}
