import SwiftUI
import UIKit

/// Editor area: breadcrumbs + tab bar on top (VS Code style) + Monaco below.
/// The WKWebView instance is kept in a shared holder so AIAgentPanel can
/// call insertText on the same web view.
struct EditorView: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var liveServer: LiveServer
    /// Dibaca supaya perubahan EditorSettings (wrap/minimap/font/tema)
    /// me-render ulang view ini -> MonacoWebView.updateUIView jalan dan
    /// menerapkan opsi baru ke Monaco. Nilai dibaca via .shared, bukan
    /// injection dari CodePadApp.
    @ObservedObject private var editorSettings = EditorSettings.shared

    // --- Find in file (v1.0, A1) ---
    @State private var showFind = false
    @State private var findQuery = ""
    @State private var caseSensitive = false
    @State private var currentMatchIndex = 0
    @FocusState private var findFieldFocused: Bool

    // --- Breadcrumbs (v1.0, A3): path folder terakhir yang disalin. ---
    @State private var copiedPath: String?

    // --- Format Document (v1.4): token naik tiap kali format diminta;
    // pesan hasil tampil sebentar di tab bar, lalu hilang sendiri. ---
    @State private var formatToken = 0
    @State private var formatMessage: String?
    @State private var formatMessageIsError = false

    // --- Go to Line (v1.5): sheet + token ke MonacoWebView. ---
    @State private var showGoToLine = false
    @State private var goToLineToken = 0
    @State private var goToLineValue = 1

    // --- Go to Symbol (v1.6): sheet daftar simbol file aktif. ---
    @State private var showGoToSymbol = false

    // --- Auto-apply AI (v1.7): banner "Urungkan" + garis hijau inline. ---
    @State private var aiBanner: AIBanner?
    @State private var changedLines: [Int] = []
    @State private var changedLinesToken = 0

    // --- Problems panel (v1.8): diagnostics Monaco + marker TODO. ---
    @State private var showProblems = false
    @State private var monacoProblems: [ProblemItem] = []
    /// Marker TODO/FIXME/XXX/HACK di file aktif — dihitung dari isi
    /// file (berlaku semua bahasa, termasuk yang tidak punya language
    /// service Monaco seperti Swift/Python).
    private var todoProblems: [ProblemItem] {
        guard let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo else { return [] }
        let markers = ["TODO", "FIXME", "XXX", "HACK"]
        var out: [ProblemItem] = []
        let lines = tab.content.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let upper = line.uppercased()
            for marker in markers {
                guard let range = upper.range(of: marker) else { continue }
                let col = upper.distance(from: upper.startIndex, to: range.lowerBound) + 1
                out.append(ProblemItem(severity: "info",
                                       message: "\(marker): \(line.trimmingCharacters(in: .whitespaces))",
                                       line: index + 1, column: max(1, col), code: marker))
                break
            }
        }
        return out
    }
    /// Semua masalah: diagnostics Monaco + TODO, urut per baris.
    private var allProblems: [ProblemItem] {
        (monacoProblems + todoProblems).sorted { $0.line < $1.line }
    }
    private var problemErrorCount: Int { allProblems.filter { $0.severity == "error" }.count }

    // --- Trigger Suggest (v1.8): token ke MonacoWebView. ---
    @State private var suggestToken = 0

    // --- Rename File (v1.8, F2): sheet ganti nama file aktif. ---
    @State private var showRename = false
    /// Echo contentChanged dari apply itu sendiri (setValue) — JANGAN
    /// dianggap ketikan user (kalau tidak, banner langsung hilang
    /// begitu apply selesai). Satu echo pertama diabaikan, ketikan
    /// berikutnya menghapus banner + decoration.
    @State private var suppressDecorationClearOnce = false

    /// Isi banner "AI mengubah file" (v1.7).
    private struct AIBanner: Identifiable {
        let id = UUID()
        let fileName: String
        let fileURL: URL
        let addedCount: Int
        let removedCount: Int
    }

    /// Tab bar (v1.8: diekstrak dari body — satu HStack raksasa
    /// bikin compiler kehabisan waktu type-check; pelajaran v1.4.2).
    @ViewBuilder private var tabBar: some View {
        HStack(spacing: 0) {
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
            // Tombol Run (v1.2): file .js/.py — Lokal = JS saja,
            // Remote = Node/Python beneran di VPS. Panel terminal
            // otomatis terbuka (ContentView) dan menjalankan file.
            if let tab = fileStore.activeTab, !tab.isImage,
               tab.file.fileExtension == "js" || tab.file.fileExtension == "py" {
                Button {
                    NotificationCenter.default.post(name: .runActiveFile, object: nil)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill").font(.system(size: 11))
                        Text("Run").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.green)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.green.opacity(0.15))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .help("Run file ini — .js: JS lokal (Node-shim); .py: Python lokal (Pyodide) atau Remote VPS")
            }
            // Tombol Go Live (v1.1): hanya saat tab aktif file HTML.
            // Tap pertama = start server + buka preview; tap lagi
            // saat server jalan = stop server. (Split editor v1.5 ada
            // di bawah — kolom kanan HANYA tab yang berbeda dari kiri,
            // jadi jebakan v1.0 dua WKWebView untuk tab yang sama
            // tidak terjadi.)
            if let tab = fileStore.activeTab, !tab.isImage,
               tab.file.fileExtension == "html" || tab.file.fileExtension == "htm" {
                Button {
                    if liveServer.isRunning {
                        NotificationCenter.default.post(name: .stopLiveServer, object: nil)
                    } else {
                        NotificationCenter.default.post(name: .goLive, object: nil)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: liveServer.isRunning ? "stop.circle.fill" : "play.circle.fill")
                            .font(.system(size: 12))
                        Text(liveServer.isRunning ? "Stop" : "Go Live")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(liveServer.isRunning ? .red : .green)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background((liveServer.isRunning ? Color.red : Color.green).opacity(0.15))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .help(liveServer.isRunning ? "Stop Live Server" : "Go Live — jalankan preview HTML ini")
            }
            // Tombol Preview Markdown (v1.4): hanya file .md.
            if let tab = fileStore.activeTab, !tab.isImage,
               tab.file.fileExtension == "md" || tab.file.fileExtension == "markdown" {
                Button {
                    NotificationCenter.default.post(name: .toggleMarkdownPreview, object: nil)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Preview Markdown di panel kanan")
            }
            // Tombol Format Document (v1.4): formatter bawaan Monaco.
            if let tab = fileStore.activeTab, !tab.isImage {
                Button { requestFormat() } label: {
                    Image(systemName: "paintbrush")
                        .font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Format Document (Cmd+Shift+F)")
            }
            // Tombol Riwayat File (v1.4): snapshot sebelum perubahan AI.
            if let tab = fileStore.activeTab, !tab.isImage {
                Button {
                    NotificationCenter.default.post(name: .showFileHistory, object: nil)
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Riwayat file — pulihkan isi sebelum perubahan AI")
            }
            // Tombol Split Editor (v1.5): buka/tutup kolom kanan.
            // Kolom kanan hanya menampilkan tab yang BERBEDA dari
            // tab aktif kiri (aturan di SplitEditorView).
            if fileStore.activeTab != nil {
                Button {
                    NotificationCenter.default.post(name: .toggleSplitEditor, object: nil)
                } label: {
                    Image(systemName: "sidebar.squares.right")
                        .font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Split Editor Right — dua file berdampingan")
            }
            // Tombol Problems (v1.8): buka/tutup panel masalah file
            // aktif (diagnostics Monaco + TODO/FIXME). Badge = jumlah
            // masalah; merah kalau ada error.
            if let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo {
                Button { showProblems.toggle() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 12))
                        if !allProblems.isEmpty {
                            Text("\(allProblems.count)")
                                .font(.system(size: 10, weight: .bold))
                        }
                    }
                    .foregroundColor(problemErrorCount > 0 ? .red : (showProblems ? .white : Color(white: 0.6)))
                    .frame(height: 28)
                    .padding(.horizontal, 4)
                    .background(showProblems ? Color(white: 0.25) : Color.clear)
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .help(allProblems.isEmpty ? "Problems — tidak ada masalah di file ini" : "Problems — \(allProblems.count) masalah di file ini")
            }
            // Pesan hasil Format (v1.4): tampil 2 detik, lalu hilang.
            if let msg = formatMessage {
                Text(msg)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(formatMessageIsError ? .orange : .green)
                    .lineLimit(1)
                    .padding(.trailing, 4)
            }
            // Tombol Find (A1).
            if let tab = fileStore.activeTab, !tab.isImage {
                Button { toggleFind() } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundColor(showFind ? .white : Color(white: 0.6))
                        .frame(width: 28, height: 28)
                        .background(showFind ? Color(white: 0.25) : Color.clear)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8)
                .help("Cari di file (Cmd+F)")
            }
        }
        .frame(height: 35)
        .background(editorSettings.uiTheme.sidebarBackground)
    }

    /// Area editor (v1.8: diekstrak dari body — alasan sama).
    /// Monaco editor (v1.8: diekstrak dari editorArea — initializer
    /// dengan ~20 argumen bikin type-checker timeout).
    private func monacoEditorView(for tab: EditorTab) -> some View {
        MonacoWebView(
            text: Binding(
                get: { tab.content },
                set: { _ in }
            ),
            language: tab.language,
            onTextChange: { newText in
                fileStore.updateActiveTabContent(newText)
                // v1.7: ketikan user menghapus banner + garis
                // hijau. Echo dari apply sendiri diabaikan
                // sekali (lihat suppressDecorationClearOnce).
                if suppressDecorationClearOnce {
                    suppressDecorationClearOnce = false
                } else if aiBanner != nil {
                    clearAIBanner()
                }
            },
            onCursorChange: { line, col in
                guard var t = fileStore.activeTab else { return }
                t.cursorLine = line; t.cursorColumn = col
                fileStore.activeTab = t
            },
            revealLine: fileStore.pendingJumpLine,
            onRevealConsumed: { fileStore.pendingJumpLine = nil },
            formatToken: formatToken,
            onFormatConsumed: { formatToken = 0 },
            onFormatResult: { status, message in handleFormatResult(status: status, message: message) },
            goToLineToken: goToLineToken,
            goToLineValue: goToLineValue,
            onGoToLineConsumed: { goToLineToken = 0 },
            changedLines: changedLines,
            changedLinesToken: changedLinesToken,
            onChangedLinesConsumed: { changedLinesToken = 0 },
            onMarkersChange: { items in
                monacoProblems = items
                ProblemsStore.shared.update(from: allProblems)
            },
            suggestToken: suggestToken,
            onSuggestConsumed: { suggestToken = 0 }
        )
        // v0.3.1: satu WKWebView per tab. Sebelumnya satu web view
        // dipakai ulang untuk semua tab; saat ganti tab, konten
        // tab baru kadang tidak ter-push dan editor tampak kosong
        // (laporan Yoga: tab .xml terbuka tapi editor kosong).
        // Trade-off: ganti tab me-reload Monaco (isi dari cache
        // CDN/bundle, beberapa ratus ms), tapi isi tab dijamin benar.
        .id(tab.id)
        .background(editorSettings.uiTheme.editorBackground)
    }

    @ViewBuilder private var editorArea: some View {
        if let tab = fileStore.activeTab {
            if tab.isImage {
                // v0.3.1: preview gambar, bukan Monaco.
                ImagePreviewView(tab: tab)
            } else if tab.isVideo {
                // v1.8: preview video (MP4/MOV/M4V), bukan Monaco.
                VideoPreviewView(tab: tab)
            } else {
                VStack(spacing: 0) {
                    monacoEditorView(for: tab)
                    // Problems panel (v1.8): di bawah editor, di dalam
                    // kolom editor (bukan panel bawah ContentView —
                    // supaya state problems tetap di sini, dekat Monaco).
                    if showProblems {
                        Divider().background(Color(white: 0.15))
                        ProblemsPanel(problems: allProblems) { line in
                            fileStore.pendingJumpLine = line
                            if var t = fileStore.activeTab {
                                t.cursorLine = line
                                t.cursorColumn = 1
                                fileStore.activeTab = t
                            }
                        }
                        .frame(height: 160)
                    }
                }
            }
        } else {
            // v1.6: Welcome page beneran (logo + Open Folder / New
            // File / Open File… + Recent + shortcut) — pengganti
            // placeholder basi "CodePad v1.3.1". Tampil saat first
            // launch (onAppear di ContentView tidak lagi auto-buka
            // README) maupun saat tab TERAKHIR ditutup: activeTab
            // nil → cabang ini, Monaco lama ikut terhapus dari
            // hierarki (di-key .id(tab.id)), jadi kode lama tidak
            // bisa "nempel" seperti bug LuminaCode.
            WelcomeView()
        }
    }

    var body: some View {
        editorContent
        // Auto-apply / Diff Accept (v1.7): tampilkan banner Urungkan +
        // tandai baris hijau di Monaco. Baris yang dihapus tidak bisa
        // ditampilkan inline (sudah tidak ada di file baru) — jumlahnya
        // tampil di banner (+N/−M).
        .onReceive(NotificationCenter.default.publisher(for: .aiChangedLines)) { note in
            guard let fileName = note.userInfo?["fileName"] as? String,
                  let fileURL = note.userInfo?["fileURL"] as? URL,
                  let added = note.userInfo?["added"] as? [Int],
                  let addedCount = note.userInfo?["addedCount"] as? Int,
                  let removedCount = note.userInfo?["removedCount"] as? Int else { return }
            let banner = AIBanner(fileName: fileName, fileURL: fileURL,
                                  addedCount: addedCount, removedCount: removedCount)
            aiBanner = banner
            changedLines = added
            changedLinesToken += 1
            suppressDecorationClearOnce = true
            // Banner hilang sendiri setelah 10 detik (kalau masih banner
            // yang sama — user mungkin sudah apply lagi).
            Task {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if aiBanner?.id == banner.id { clearAIBanner() }
            }
        }
        .onChange(of: findQuery) { _, _ in currentMatchIndex = 0 }
        .onChange(of: fileStore.activeTabID) { _, _ in currentMatchIndex = 0 }
        // Ganti tab = banner + garis hijau ikut hilang (decoration milik
        // tab lama; MonacoWebView tab baru tidak punya decoration itu).
        .onChange(of: fileStore.activeTabID) { _, _ in
            if aiBanner != nil { clearAIBanner() }
        }
        // Ganti tab = markers tab lama tidak berlaku lagi; Monaco tab
        // baru melaporkan ulang ~800ms setelah siap (lihat monaco.html).
        .onChange(of: fileStore.activeTabID) { _, _ in
            monacoProblems = []
            ProblemsStore.shared.update(from: allProblems)
        }
        // TODO di file aktif berubah saat mengetik — StatusBar ikut
        // update (angka error/warning dari ProblemsStore).
        .onChange(of: fileStore.activeTab?.content) { _, _ in
            ProblemsStore.shared.update(from: allProblems)
        }
        .sheet(isPresented: $showGoToLine) {
            if let tab = fileStore.activeTab, !tab.isImage {
                GoToLineView(lineCount: max(1, tab.content.components(separatedBy: "\n").count)) { line in
                    goToLineValue = line
                    goToLineToken += 1
                }
            }
        }
        .sheet(isPresented: $showGoToSymbol) {
            if let tab = fileStore.activeTab, !tab.isImage {
                GoToSymbolView(
                    symbols: OutlineService.symbols(fileExtension: tab.file.fileExtension,
                                                    content: tab.content)
                ) { symbol in
                    if let current = fileStore.activeTab {
                        fileStore.openFileAtLine(current.file, line: symbol.line)
                    }
                }
            }
        }
        .sheet(isPresented: $showRename) {
            if let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo {
                RenameFileView(currentName: tab.title) { newName in
                    fileStore.renameItem(tab.file, to: newName)
                }
            }
        }
    }

    /// Konten editor + handler notifikasi ringan (v1.8:
    /// dipisah dari body — VStack + ~20 modifier dalam satu
    /// ekspresi bikin compiler timeout; pelajaran v1.4.2).
    private var editorContent: some View {
        VStack(spacing: 0) {
            // --- Breadcrumbs (A3): root > subfolder > ... > file ---
            if fileStore.activeTab != nil {
                breadcrumbBar
                Divider().background(Color(white: 0.15))
            }

            // --- Tab bar ---
            tabBar
            Divider().background(Color(white: 0.15))

            // --- Find bar (A1) ---
            if showFind, let tab = fileStore.activeTab, !tab.isImage {
                findBar
                Divider().background(Color(white: 0.15))
            }

            // --- Banner auto-apply AI (v1.7): "AI mengubah <file> — Urungkan". ---
            if let banner = aiBanner {
                aiBannerBar(banner)
                Divider().background(Color(white: 0.15))
            }

            // --- Editor ---
            editorArea
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleFind)) { _ in
            toggleFind()
        }
        .onReceive(NotificationCenter.default.publisher(for: .formatDocument)) { _ in
            requestFormat()
        }
        // Go to Line (v1.5): sheet + Format on Save (v1.5): FileStore
        // meminta format sebelum tulis tertunda (~0,7 detik).
        .onReceive(NotificationCenter.default.publisher(for: .showGoToLine)) { _ in
            guard let tab = fileStore.activeTab, !tab.isImage else { return }
            showGoToLine = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .formatBeforeSave)) { _ in
            requestFormat()
        }
        // Go to Symbol (v1.6): sheet daftar simbol file aktif.
        .onReceive(NotificationCenter.default.publisher(for: .showGoToSymbol)) { _ in
            guard let tab = fileStore.activeTab, !tab.isImage else { return }
            showGoToSymbol = true
        }
        // Problems panel (v1.8): toggle dari tombol tab bar /
        // Command Palette / menu View.
        .onReceive(NotificationCenter.default.publisher(for: .toggleProblems)) { _ in
            guard let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo else { return }
            showProblems.toggle()
        }
        // Trigger Suggest (v1.8): paksa popup IntelliSense di Monaco.
        .onReceive(NotificationCenter.default.publisher(for: .triggerSuggest)) { _ in
            guard let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo else { return }
            suggestToken += 1
        }
        // Rename File (v1.8, F2): sheet ganti nama file aktif.
        .onReceive(NotificationCenter.default.publisher(for: .showRenameFile)) { _ in
            guard let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo else { return }
            showRename = true
        }
        // F2 (v1.8): keyboard eksternal — buka sheet Rename untuk file
        // aktif. .onKeyPress butuh iOS 17+ (deployment target 17.0).
        // KeyEquivalent TIDAK punya .f2 di SDK Xcode 16 — F2 ditulis
        // sebagai karakter Unicode private-use U+F702 (kode yang sama
        // dipakai UIKeyCommand / NSF2FunctionKey). Kalau di iPad tidak
        // ke-trigger, Rename tetap bisa lewat menu File / Command Palette.
        .onKeyPress(KeyEquivalent("\u{F702}")) {
            guard let tab = fileStore.activeTab, !tab.isImage, !tab.isVideo else { return .ignored }
            showRename = true
            return .handled
        }
    }

    // MARK: - Banner auto-apply AI (v1.7)

    /// Sembunyikan banner + hapus decoration hijau (token naik dengan
    /// changedLines kosong → MonacoWebView memanggil clearChangedLines).
    private func clearAIBanner() {
        aiBanner = nil
        if !changedLines.isEmpty {
            changedLines = []
            changedLinesToken += 1
        }
    }

    private func aiBannerBar(_ banner: AIBanner) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12))
                .foregroundColor(.green)
            Text("AI mengubah \(banner.fileName)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
            Text("+\(banner.addedCount) −\(banner.removedCount)")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.green)
            Spacer()
            Button("Urungkan") {
                // Pulihkan snapshot SEBELUM apply (dibuat applyAIContent
                // sebelum menimpa isi). Kalau snapshot tidak ada (tidak
                // mungkin dalam alur normal), jangan ngapa-ngapain.
                if let snap = fileStore.latestSnapshot(for: banner.fileURL) {
                    fileStore.restoreSnapshot(snap)
                }
                clearAIBanner()
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.green.opacity(0.35))
            .cornerRadius(6)
            .buttonStyle(.plain)
            .help("Kembalikan isi file seperti sebelum perubahan AI")
            Button {
                clearAIBanner()
            } label: {
                Image(systemName: "xmark").font(.system(size: 11))
                    .foregroundColor(Color(white: 0.6))
            }
            .buttonStyle(.plain)
            .help("Tutup banner (perubahan AI tetap diterapkan)")
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Color(red: 0.10, green: 0.24, blue: 0.10))
    }

    // MARK: - Breadcrumbs (A3)

    /// Satu segmen breadcrumb: nama tampil, path folder penuh kalau segmen
    /// berupa folder (nil untuk file — tap file tidak ngapa-ngapain).
    private struct BreadcrumbSegment: Hashable {
        let name: String
        let folderPath: String?
    }

    /// [root, subfolder..., file] untuk tab aktif, relatif ke rootURL.
    private var breadcrumbSegments: [BreadcrumbSegment] {
        guard let tab = fileStore.activeTab else { return [] }
        let rootPath = fileStore.rootURL.path
        let filePath = tab.file.url.path
        guard filePath.hasPrefix(rootPath) else {
            // File di luar root (seharusnya tidak terjadi) — tampilkan
            // root + nama file saja.
            return [
                BreadcrumbSegment(name: fileStore.rootName, folderPath: rootPath),
                BreadcrumbSegment(name: tab.title, folderPath: nil),
            ]
        }
        var rel = String(filePath.dropFirst(rootPath.count))
        if rel.hasPrefix("/") { rel.removeFirst() }
        let parts = rel.split(separator: "/").map(String.init)
        guard !parts.isEmpty else {
            return [BreadcrumbSegment(name: fileStore.rootName, folderPath: rootPath)]
        }
        var segments: [BreadcrumbSegment] = [
            BreadcrumbSegment(name: fileStore.rootName, folderPath: rootPath)
        ]
        var acc = fileStore.rootURL
        for (index, part) in parts.enumerated() {
            if index == parts.count - 1 {
                segments.append(BreadcrumbSegment(name: part, folderPath: nil))
            } else {
                acc = acc.appendingPathComponent(part)
                segments.append(BreadcrumbSegment(name: part, folderPath: acc.path))
            }
        }
        return segments
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(breadcrumbSegments.enumerated()), id: \.element) { index, segment in
                        if index > 0 {
                            Text("›").font(.system(size: 12)).foregroundColor(Color(white: 0.5))
                        }
                        if let folderPath = segment.folderPath {
                            Button {
                                // v1.9 — tap segmen folder = buka folder itu
                                // di Explorer (expand rantai + highlight).
                                // Path tetap disalin seperti sebelumnya.
                                UIPasteboard.general.string = folderPath
                                copiedPath = folderPath
                                NotificationCenter.default.post(
                                    name: .expandFolderInExplorer, object: nil,
                                    userInfo: ["path": folderPath])
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    if copiedPath == folderPath { copiedPath = nil }
                                }
                            } label: {
                                Text(segment.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(white: 0.75))
                            }
                            .buttonStyle(.plain)
                            .help("Tap untuk membuka folder ini di Explorer (path juga disalin)")
                        } else {
                            Text(segment.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            if let copied = copiedPath {
                Text("Disalin: \(copied)")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.6))
                    .lineLimit(1)
                    .padding(.trailing, 12)
            }
        }
        .frame(height: 24)
        .background(editorSettings.uiTheme.sidebarBackground)
    }

    // MARK: - Find in file (A1)

    /// Baris (1-based) yang mengandung query di konten tab aktif.
    /// Pencarian murni Swift, per baris — tanpa mengubah konten.
    private var findMatches: [Int] {
        guard let tab = fileStore.activeTab, !tab.isImage, !findQuery.isEmpty else { return [] }
        let lines = tab.content.components(separatedBy: "\n")
        let needle = caseSensitive ? findQuery : findQuery.lowercased()
        var result: [Int] = []
        for (index, line) in lines.enumerated() {
            let haystack = caseSensitive ? line : line.lowercased()
            if haystack.contains(needle) { result.append(index + 1) }
        }
        return result
    }

    private var findLabel: String {
        let matches = findMatches
        if matches.isEmpty { return "0 match" }
        let clamped = min(currentMatchIndex, matches.count - 1)
        return "\(clamped + 1) dari \(matches.count)"
    }

    private func toggleFind() {
        // Find hanya untuk tab teks; di tab gambar / tanpa tab, abaikan.
        guard let tab = fileStore.activeTab, !tab.isImage else { return }
        showFind.toggle()
        if showFind {
            DispatchQueue.main.async { findFieldFocused = true }
        }
    }

    // MARK: - Format Document (v1.4)

    /// Minta format sekali: naikkan token → MonacoWebView.updateUIView
    /// memanggil coordinator.formatDocument() → monaco.html.
    private func requestFormat() {
        guard let tab = fileStore.activeTab, !tab.isImage else { return }
        formatToken += 1
    }

    /// Hasil format dari JS (via MonacoWebView.onFormatResult).
    /// "ok" → pesan hijau sebentar; sisanya → lastError yang jelas,
    /// jangan klaim berhasil kalau formatter tidak ada.
    private func handleFormatResult(status: String, message: String?) {
        switch status {
        case "ok":
            showTransientFormatMessage("✓ Diformat", isError: false)
        case "no-formatter":
            let lang = fileStore.activeTab?.language ?? "bahasa ini"
            fileStore.lastError = "Tidak ada formatter untuk \(lang) — coba file JS/JSON/HTML/CSS."
            showTransientFormatMessage("Tidak ada formatter", isError: true)
        case "not-ready":
            fileStore.lastError = "Editor belum siap — coba Format lagi sebentar lagi."
            showTransientFormatMessage("Editor belum siap", isError: true)
        default:
            fileStore.lastError = "Format gagal: \(message ?? "error tidak diketahui")"
            showTransientFormatMessage("Format gagal", isError: true)
        }
    }

    private func showTransientFormatMessage(_ text: String, isError: Bool) {
        formatMessage = text
        formatMessageIsError = isError
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if formatMessage == text { formatMessage = nil }
        }
    }

    /// Lompat ke match ke-`index` (cycling): pakai mekanisme revealLine
    /// yang sudah ada (pendingJumpLine + cursorLine), sama seperti
    /// Code Search v0.3.
    private func jumpToMatch(at index: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        let clamped = ((index % matches.count) + matches.count) % matches.count
        currentMatchIndex = clamped
        let line = matches[clamped]
        fileStore.pendingJumpLine = line
        if var tab = fileStore.activeTab {
            tab.cursorLine = line
            tab.cursorColumn = 1
            fileStore.activeTab = tab
        }
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
            TextField("Cari di file…", text: $findQuery)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .textFieldStyle(.plain)
                .focused($findFieldFocused)
                .onSubmit { jumpToMatch(at: currentMatchIndex) }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Text(findLabel)
                .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                .frame(minWidth: 56, alignment: .trailing)
            Button { jumpToMatch(at: currentMatchIndex - 1) } label: {
                Image(systemName: "chevron.up").font(.system(size: 12))
                    .foregroundColor(findMatches.isEmpty ? Color(white: 0.35) : .white)
            }
            .buttonStyle(.plain).disabled(findMatches.isEmpty)
            .help("Match sebelumnya")
            Button { jumpToMatch(at: currentMatchIndex + 1) } label: {
                Image(systemName: "chevron.down").font(.system(size: 12))
                    .foregroundColor(findMatches.isEmpty ? Color(white: 0.35) : .white)
            }
            .buttonStyle(.plain).disabled(findMatches.isEmpty)
            .help("Match berikutnya")
            Button { caseSensitive.toggle() } label: {
                Text("Aa")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(caseSensitive ? .white : Color(white: 0.6))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(caseSensitive ? Color(white: 0.3) : Color.clear)
                    .cornerRadius(4)
            }
            .buttonStyle(.plain)
            .help(caseSensitive ? "Case sensitive: aktif" : "Case sensitive: mati")
            Button { showFind = false } label: {
                Image(systemName: "xmark").font(.system(size: 11))
                    .foregroundColor(Color(white: 0.6))
            }
            .buttonStyle(.plain)
            .help("Tutup Find")
        }
        .padding(.horizontal, 12)
        .frame(height: 35)
        .background(editorSettings.uiTheme.inputBackground)
    }
}

extension Notification.Name {
    /// Auto-apply / Diff Accept (v1.7): EditorView menampilkan banner
    /// "Urungkan" + garis hijau inline. userInfo: "added" [Int] (nomor
    /// baris baru yang ditambah), "addedCount" Int, "removedCount" Int,
    /// "fileName" String, "fileURL" URL. Didefinisikan sekali di sini.
    static let aiChangedLines = Notification.Name("CodePad.aiChangedLines")
    /// Toggle Find bar di EditorView (dipakai tombol kaca pembesar; siap
    /// dipanggil dari .commands Cmd+F tanpa mengedit CodePadApp).
    static let toggleFind = Notification.Name("CodePad.toggleFind")
    /// Format Document (v1.4): EditorView menaikkan formatToken.
    /// Dipakai tombol Format, Command Palette, dan menu Edit Cmd+Shift+F.
    static let formatDocument = Notification.Name("CodePad.formatDocument")
    /// Format on Save (v1.5): FileStore meminta EditorView memformat
    /// tab aktif sebelum tulis tertunda. Dipakai saveTab (toggle ON).
    static let formatBeforeSave = Notification.Name("CodePad.formatBeforeSave")
    /// Trigger Suggest (v1.8): EditorView menaikkan suggestToken →
    /// MonacoWebView memanggil window.triggerSuggest() di monaco.html.
    /// Dipakai Command Palette. Didefinisikan sekali di sini.
    static let triggerSuggest = Notification.Name("CodePad.triggerSuggest")
}

private struct EditorTabView: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared
    let tab: EditorTab
    let isActive: Bool

    var body: some View {
        HStack(spacing: 6) {
            // v1.6: warna ikon per tipe file (FileIcon via FileItem).
            Image(systemName: tab.file.iconName).font(.system(size: 11)).foregroundColor(tab.file.iconColor)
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
        .background(isActive ? editorSettings.uiTheme.tabActiveBackground : editorSettings.uiTheme.tabBackground)
        .onTapGesture { fileStore.activeTabID = tab.id }
    }
}

/// v0.3.1: preview gambar (PNG/JPG/WebP/dll) — dibuka dari Explorer.
/// Bukan Monaco, bukan teks: gambar ditampilkan apa adanya, tidak bisa
/// diedit, dan tidak pernah disimpan ulang (jadi file asli aman).
private struct ImagePreviewView: View {
    let tab: EditorTab
    @ObservedObject private var editorSettings = EditorSettings.shared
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
            .background(editorSettings.uiTheme.sidebarBackground)
            Divider().background(Color(white: 0.15))

            if let img = uiImage {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(16)
                }
                .background(editorSettings.uiTheme.editorBackground)
            } else if let err = loadError {
                VStack(spacing: 8) {
                    Image(systemName: "photo.slash").font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                    Text(err).font(.system(size: 13)).foregroundColor(.red).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(editorSettings.uiTheme.editorBackground)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(editorSettings.uiTheme.editorBackground)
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
