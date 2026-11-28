import SwiftUI

/// Editor area: tab bar on top (VS Code style) + Monaco editor below.
/// The WKWebView instance is kept in a shared holder so AIAgentPanel can
/// call insertText on the same web view.
struct EditorView: View {
    @EnvironmentObject private var fileStore: FileStore

    var body: some View {
        VStack(spacing: 0) {
            // --- Tab bar ---
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(fileStore.openTabs) { tab in
                        EditorTabView(tab: tab, isActive: tab.id == fileStore.activeTabID)
                    }
                    if fileStore.openTabs.isEmpty {
                        Text("Tidak ada file terbuka — pilih file di Explorer.")
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.55))
                            .padding(.horizontal, 12)
                            .frame(height: 35)
                    }
                }
            }
            .frame(height: 35)
            .background(Color(hex: 0x252526))
            Divider().background(Color(white: 0.15))

            // --- Editor ---
            if let tab = fileStore.activeTab {
                if tab.isImage {
                    // v0.3.1: preview gambar, bukan Monaco.
                    ImagePreviewView(tab: tab)
                } else {
                    MonacoWebView(
                        text: Binding(
                            get: { tab.content },
                            set: { _ in }
                        ),
                        language: tab.language,
                        onTextChange: { newText in fileStore.updateActiveTabContent(newText) },
                        onCursorChange: { line, col in
                            guard var t = fileStore.activeTab else { return }
                            t.cursorLine = line; t.cursorColumn = col
                            fileStore.activeTab = t
                        },
                        revealLine: fileStore.pendingJumpLine,
                        onRevealConsumed: { fileStore.pendingJumpLine = nil }
                    )
                    // v0.3.1: satu WKWebView per tab. Sebelumnya satu web view
                    // dipakai ulang untuk semua tab; saat ganti tab, konten
                    // tab baru kadang tidak ter-push dan editor tampak kosong
                    // (laporan Yoga: tab .xml terbuka tapi editor kosong).
                    // Trade-off: ganti tab me-reload Monaco (isi dari cache
                    // CDN/bundle, beberapa ratus ms), tapi isi tab dijamin benar.
                    .id(tab.id)
                    .background(Color(hex: 0x1E1E1E))
                }
            } else {
                // VS Code empty-editor welcome screen.
                VStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 48)).foregroundColor(Color(white: 0.3))
                    Text("CodePad v0.3.1").font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                    Text("Buka file dari Explorer, atau tekan Cmd+P untuk mencari file.")
                        .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                    Text("AI Agent: ikon sparkles di kiri • Settings: Cmd+,")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1E1E1E))
            }
        }
    }
}

private struct EditorTabView: View {
    @EnvironmentObject private var fileStore: FileStore
    let tab: EditorTab
    let isActive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: tab.file.iconName).font(.system(size: 11)).foregroundColor(.blue)
            Text(tab.title).font(.system(size: 12)).foregroundColor(.white).lineLimit(1)
            if tab.isDirty {
                // Dot 10pt ala VS Code — BISA DI-TAP untuk menyimpan file ini.
                // Kalau tab ditutup lewat X, closeTab() menyimpan dulu.
                Button { fileStore.saveTab(tab) } label: {
                    Circle().fill(Color.white).frame(width: 10, height: 10)
                }
                .buttonStyle(.plain)
                .frame(width: 16, height: 16)
                .help("Belum tersimpan — tap untuk menyimpan \(tab.title)")
            } else {
                Button { fileStore.closeTab(tab) } label: {
                    Image(systemName: "xmark").font(.system(size: 9)).foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 35)
        .background(isActive ? Color(hex: 0x1E1E1E) : Color(hex: 0x2D2D2D))
        .onTapGesture { fileStore.activeTabID = tab.id }
    }
}

/// v0.3.1: preview gambar (PNG/JPG/WebP/dll) — dibuka dari Explorer.
/// Bukan Monaco, bukan teks: gambar ditampilkan apa adanya, tidak bisa
/// diedit, dan tidak pernah disimpan ulang (jadi file asli aman).
private struct ImagePreviewView: View {
    let tab: EditorTab
    @State private var uiImage: UIImage?
    @State private var loadError: String?

    var body: some View {
        VStack(spacing: 0) {
            // Header info: nama + dimensi + ukuran file.
            HStack(spacing: 8) {
                Image(systemName: "photo").font(.system(size: 12)).foregroundColor(.blue)
                Text(tab.title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                if let img = uiImage {
                    Text("\(Int(img.size.width)) × \(Int(img.size.height)) px")
                        .font(.system(size: 11)).foregroundColor(Color(white: 0.6))
                }
                Text(formattedSize(tab.fileSize))
                    .font(.system(size: 11)).foregroundColor(Color(white: 0.6))
                Spacer()
                Text("Preview — tidak bisa diedit").font(.system(size: 11)).foregroundColor(Color(white: 0.5))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(hex: 0x252526))
            Divider().background(Color(white: 0.15))

            if let img = uiImage {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(16)
                }
                .background(Color(hex: 0x1E1E1E))
            } else if let err = loadError {
                VStack(spacing: 8) {
                    Image(systemName: "photo.slash").font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                    Text(err).font(.system(size: 13)).foregroundColor(.red).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1E1E1E))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: 0x1E1E1E))
            }
        }
        .task(id: tab.id) {
            // Muat di background: file gambar bisa besar (MB).
            let url = tab.file.url
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }.value
            if let image {
                uiImage = image
            } else {
                loadError = "Tidak bisa menampilkan gambar \(tab.title) (file rusak / belum ter-download dari iCloud)."
            }
        }
    }

    private func formattedSize(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }
}
