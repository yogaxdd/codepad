import SwiftUI

/// VS Code Status Bar — bottom, blue #007ACC, white 12pt text.
/// Left: branch + errors/warnings. Right: file size, lines, words/chars
/// (only when codepad.ext.wordCount is ON), Ln/Col, language, encoding,
/// tab size, saved status, Share (E14) and terminal toggle.
/// Single line: on narrow screens some items are hidden instead of
/// overflowing (.lineLimit(1) + minimumScaleFactor as a second guard).
struct StatusBar: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var liveServer: LiveServer
    @ObservedObject private var editorSettings = EditorSettings.shared
    /// v1.8: angka error/warning beneran dari ProblemsStore (ditulis
    /// EditorView saat markers Monaco berubah) — bukan lagi "0" hardcoded.
    @ObservedObject private var problemsStore = ProblemsStore.shared
    /// Word count toggle (contract key, default true). @AppStorage reads
    /// the same key and re-renders the bar when another view flips it.
    @AppStorage("codepad.ext.wordCount") private var wordCountEnabled = true

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // iPad portrait (~820) still shows everything; split-view /
            // narrow windows drop the nice-to-haves first.
            let narrow = width < 700
            let veryNarrow = width < 520
            HStack(spacing: 14) {
                if !veryNarrow {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 11))
                        // v1.4: cabang git asli dari .git/HEAD (FileStore
                        // refreshGitBranch); kalau tidak ada .git → "main".
                        Text(fileStore.gitBranch).font(.system(size: 12))
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle").font(.system(size: 11))
                        Text("\(problemsStore.errorCount)")
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 11))
                        Text("\(problemsStore.warningCount)")
                    }
                    .font(.system(size: 12))
                }
                Spacer()
                // v1.1: indikator Live Server — tap = buka/tutup preview.
                // Stop server lewat tombol Stop di panel preview / Go Live.
                if liveServer.isRunning {
                    Button {
                        NotificationCenter.default.post(name: .toggleLivePreview, object: nil)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 7))
                                .foregroundColor(.green)
                            Text("Live :\(liveServer.port)")
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Live Server jalan di localhost:\(liveServer.port) — tap untuk buka/tutup preview")
                }
                if let tab = fileStore.activeTab {
                    // v1.8: tab preview (gambar/video) tidak punya Ln/Col,
                    // encoding, atau status Saved — semua guard di bawah
                    // memakai isPreviewTab, bukan cuma isImage.
                    let isPreviewTab = tab.isImage || tab.isVideo
                    if !isPreviewTab {
                        Text("Ln \(tab.cursorLine), Col \(tab.cursorColumn)")
                        if !narrow {
                            Text("\(lineCount(of: tab)) baris")
                            if wordCountEnabled {
                                Text("\(wordCount(of: tab)) kata · \(tab.content.count) karakter")
                            }
                        }
                    }
                    if !veryNarrow {
                        Text(formatBytes(byteCount(of: tab)))
                    }
                    Text(tab.isImage ? "Gambar" : (tab.isVideo ? "Video" : tab.language.capitalized))
                    if !isPreviewTab {
                        Text("UTF-8")
                    }
                    if !narrow {
                        Text("Spaces: 2")
                    }
                    // Saved / Unsaved — only meaningful for text tabs
                    // (image/video tabs are never edited/saved as text).
                    if !isPreviewTab {
                        if tab.isDirty {
                            HStack(spacing: 3) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 7))
                                    .foregroundColor(.orange)
                                Text("Unsaved")
                            }
                        } else {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.green)
                                Text("Saved")
                            }
                        }
                    }
                    // E14 — Share / Export: system share sheet (Files,
                    // AirDrop, …) for the real file on disk. Works for
                    // text and image tabs alike. ShareLink handles the
                    // file URL directly; no custom ShareSheet needed.
                    ShareLink(item: tab.file.url) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help("Bagikan file")
                } else {
                    Text("Tidak ada file aktif")
                }
                Button { NotificationCenter.default.post(name: .toggleTerminal, object: nil) } label: {
                    Image(systemName: "terminal").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Toggle Terminal")
                // Zen Mode (v1.4): sembunyikan Activity Bar + Sidebar +
                // Status Bar; keluar lewat tombol "Keluar Zen" di pojok
                // editor atau Command Palette yang sama.
                Button { NotificationCenter.default.post(name: .toggleZenMode, object: nil) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Zen Mode — editor fullscreen, tanpa panel")
            }
            .font(.system(size: 12))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 12)
        }
        .frame(height: 24)
        .background(editorSettings.uiTheme.statusBackground)
    }

    // MARK: - Active tab stats (computed from the live tab content)

    private func byteCount(of tab: EditorTab) -> Int {
        if tab.fileSize > 0 { return Int(tab.fileSize) }
        return tab.content.utf8.count
    }

    private func lineCount(of tab: EditorTab) -> Int {
        tab.content.components(separatedBy: "\n").count
    }

    private func wordCount(of tab: EditorTab) -> Int {
        tab.content.split(whereSeparator: \.isWhitespace).count
    }

    private func formatBytes(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024.0) }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }
}
