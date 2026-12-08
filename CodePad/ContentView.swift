import SwiftUI

/// Root layout — VS Code Dark+ workbench, iPad landscape-first:
/// [Activity Bar 48] [Sidebar 260] [Editor + Terminal] [AI Panel 320?]
/// [Status Bar 24, biru #007ACC]
struct ContentView: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var liveServer: LiveServer
    @State private var activity: ActivityItem = .explorer
    @ObservedObject private var editorSettings = EditorSettings.shared
    @State private var showAIPanel = false
    @State private var showTerminal = false
    @State private var showCommandPalette = false
    @State private var showSettings = false
    @State private var showLivePreview = false
    // v1.4: Markdown Preview (panel kanan) + Riwayat File (sheet) + Zen.
    @State private var showMarkdownPreview = false
    @State private var showHistory = false
    @State private var showZen = false
    // v1.5: Split Editor — kolom kanan + tab yang ditampilkannya
    // (selalu tab yang BERBEDA dari tab aktif kiri).
    @State private var showSplit = false
    @State private var splitTabID: UUID?
    // v1.5: sheet "Open File…" dari tombol "Buka File" di state kosong
    // split — sheet-nya di sini (bukan SidebarView) supaya tetap jalan
    // saat Zen Mode menyembunyikan Sidebar.
    @State private var showSingleFilePicker = false
    // v1.8: sheet Recent (Ctrl+R / Cmd+R) — file + folder terakhir.
    @State private var showRecent = false

    /// Workbench utama — dipecah jadi 3 potong kecil (v1.4.2): memisah
    /// `body` saja TIDAK cukup, HStack-nya sendiri masih gagal
    /// type-check ("unable to type-check in reasonable time" di
    /// ContentView.swift:55, run 47134254471). Tiap potong adalah satu
    /// ekspresi kecil yang compiler bisa cerna.
    private var workbench: some View {
        HStack(spacing: 0) {
            leftChrome
            editorColumn
            rightPanels
        }
    }

    /// Activity Bar + Sidebar (disembunyikan saat Zen Mode).
    private var leftChrome: some View {
        Group {
            if !showZen {
                ActivityBar(selected: $activity, onAISelected: { showAIPanel.toggle() })
                SidebarView(selected: $activity)
            }
        }
    }

    /// Editor + Terminal (panel bawah).
    private var editorColumn: some View {
        VStack(spacing: 0) {
            splitArea
            if showTerminal {
                Divider().background(Color(white: 0.15))
                TerminalPanel()
            }
        }
    }

    /// Editor kiri + kolom split kanan (v1.5). Dipisah jadi computed
    /// property sendiri supaya tiap potong tetap kecil — pelajaran
    /// type-check timeout v1.4: jangan gabung jadi satu ekspresi besar.
    private var splitArea: some View {
        HStack(spacing: 0) {
            EditorView()
            if showSplit {
                Divider().background(Color(white: 0.15))
                SplitEditorView(splitTabID: $splitTabID) {
                    showSplit = false
                    splitTabID = nil
                }
            }
        }
    }

    /// Panel kanan: AI Agent, Live Preview (v1.1), Markdown Preview (v1.4).
    private var rightPanels: some View {
        Group {
            if showAIPanel {
                Divider().background(Color(white: 0.15))
                AIAgentPanel()
            }
            if showLivePreview {
                Divider().background(Color(white: 0.15))
                LivePreviewView()
            }
            if showMarkdownPreview {
                Divider().background(Color(white: 0.15))
                MarkdownPreviewView()
            }
        }
    }

    /// Layout dasar: workbench + Status Bar, tanpa modifier apa pun.
    private var rootLayout: some View {
        VStack(spacing: 0) {
            workbench
            // Zen Mode (v1.4): sembunyikan Status Bar juga.
            if !showZen {
                StatusBar()
            }
        }
    }

    /// Pill "Keluar Zen" di pojok kanan atas (tanpa ini user tidak bisa
    /// keluar tanpa Command Palette).
    private var zenExitButton: some View {
        Group {
            if showZen {
                Button("Keluar Zen") { showZen = false }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.black.opacity(0.6))
                    .cornerRadius(14)
                    .buttonStyle(.plain)
                    .padding(10)
            }
        }
    }

    /// Overlay Command Palette (dim background + palette di atas).
    private var paletteOverlay: some View {
        Group {
            if showCommandPalette {
                ZStack {
                    Color.black.opacity(0.45)
                        .onTapGesture { showCommandPalette = false }
                    VStack {
                        CommandPalette(isPresented: $showCommandPalette)
                        Spacer()
                    }
                    .padding(.top, 80)
                }
            }
        }
    }

    var body: some View {
        rootLayout
            .overlay(alignment: .topTrailing) { zenExitButton }
        .background(editorSettings.uiTheme.editorBackground)
        .overlay { paletteOverlay }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showHistory) { HistoryView() }
        .sheet(isPresented: $showRecent) { RecentFilesView() }
        .sheet(isPresented: $showSingleFilePicker) {
            SingleFilePicker().environmentObject(fileStore)
        }
        .modifier(NotificationsModifier(
            showMarkdownPreview: $showMarkdownPreview,
            showHistory: $showHistory,
            showZen: $showZen,
            showSettings: $showSettings,
            showCommandPalette: $showCommandPalette,
            showTerminal: $showTerminal,
            showAIPanel: $showAIPanel,
            showLivePreview: $showLivePreview,
            showSplit: $showSplit,
            splitTabID: $splitTabID,
            showSingleFilePicker: $showSingleFilePicker,
            showRecent: $showRecent,
            onGoLive: { goLive() },
            onStopLiveServer: { liveServer.stop() }
        ))

        // v1.6: TIDAK lagi auto-buka README saat first launch —
        // Welcome page (EditorView) yang tampil kalau tidak ada tab.
        // README tetap bisa dibuka dari Explorer.
        // v1.6: saat tab TERAKHIR ditutup, tutup juga kolom split
        // (supaya Welcome page dapat lebar penuh, bukan split kosong).
        .onChange(of: fileStore.openTabs.isEmpty) { _, isEmpty in
            if isEmpty {
                showSplit = false
                splitTabID = nil
            }
        }
    }

    // MARK: - Live Server (v1.1)

    /// Root yang di-serve: folder aktif, KECUALI file aktif berada di
    /// luar folder itu (Open File single) — pakai folder induk file itu.
    private func liveRoot() -> URL {
        if let tab = fileStore.activeTab {
            let rootPath = fileStore.rootURL.standardizedFileURL.path
            let filePath = tab.file.url.standardizedFileURL.path
            if !filePath.hasPrefix(rootPath + "/") && filePath != rootPath {
                return tab.file.url.deletingLastPathComponent()
            }
        }
        return fileStore.rootURL
    }

    /// Go Live: start server (kalau belum jalan) + buka panel preview.
    /// Dipanggil dari tombol Go Live, Command Palette, dan menu Run.
    private func goLive() {
        if !liveServer.isRunning {
            liveServer.start(root: liveRoot())
        }
        showLivePreview = true
    }
}

/// Semua langganan NotificationCenter ContentView, dipisah ke
/// ViewModifier sendiri (v1.4.3): 13x `.onReceive` di dalam rantai
/// modifier `body` adalah yang bikin compiler timeout — error-nya
/// menunjuk `var body` itu sendiri (ContentView.swift:73, run v1.4.2).
/// Di sini rantai dipecah dua langkah supaya tiap ekspresi tetap kecil.
private struct NotificationsModifier: ViewModifier {
    @EnvironmentObject private var fileStore: FileStore
    @Binding var showMarkdownPreview: Bool
    @Binding var showHistory: Bool
    @Binding var showZen: Bool
    @Binding var showSettings: Bool
    @Binding var showCommandPalette: Bool
    @Binding var showTerminal: Bool
    @Binding var showAIPanel: Bool
    @Binding var showLivePreview: Bool
    @Binding var showSplit: Bool
    @Binding var splitTabID: UUID?
    @Binding var showSingleFilePicker: Bool
    @Binding var showRecent: Bool
    var onGoLive: () -> Void
    var onStopLiveServer: () -> Void

    func body(content: Content) -> some View {
        let step1 = content
            .onReceive(NotificationCenter.default.publisher(for: .toggleMarkdownPreview)) { _ in
                showMarkdownPreview.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .showFileHistory)) { _ in
                showHistory = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .showRecent)) { _ in
                showRecent = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleZenMode)) { _ in
                showZen.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .openSettings)) { _ in
                showSettings = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .openCommandPalette)) { _ in
                showCommandPalette = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleTerminal)) { _ in
                showTerminal.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleSplitEditor)) { _ in
                // Split Editor (v1.5): tutup → bersihkan; buka → kanan =
                // tab terbuka pertama yang BUKAN tab aktif (kalau cuma
                // ada 1 tab, nil → state kosong "Buka File").
                if showSplit {
                    showSplit = false
                    splitTabID = nil
                } else {
                    showSplit = true
                    splitTabID = fileStore.openTabs.first(where: { $0.id != fileStore.activeTabID })?.id
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .openSingleFilePicker)) { _ in
                showSingleFilePicker = true
            }
        return step1
            .onReceive(NotificationCenter.default.publisher(for: .runActiveFile)) { _ in
                // v1.2: buka panel terminal dulu (TerminalPanel hanya
                // menerima notifikasi saat ter-mount), baru minta eksekusi.
                showTerminal = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    NotificationCenter.default.post(name: .terminalExecuteRunFile, object: nil)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleAIPanel)) { _ in
                showAIPanel.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleLivePreview)) { _ in
                showLivePreview.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .goLive)) { _ in
                onGoLive()
            }
            .onReceive(NotificationCenter.default.publisher(for: .stopLiveServer)) { _ in
                onStopLiveServer()
            }
            .onReceive(NotificationCenter.default.publisher(for: .insertSnippet)) { note in
                // v1.0: Snippet Pack — sisipkan snippet di akhir file aktif.
                guard let text = note.userInfo?["text"] as? String else { return }
                guard var tab = fileStore.activeTab, !tab.isImage else { return }
                tab.content += (tab.content.isEmpty ? "" : "\n") + text
                tab.isDirty = true
                fileStore.activeTab = tab
                fileStore.scheduleAutoSave(for: tab.id)
            }
            .onReceive(NotificationCenter.default.publisher(for: .applyAIToEditor)) { note in
                // v0.1: "Apply ke editor" appends the AI reply.
                guard let text = note.userInfo?["text"] as? String else { return }
                guard var tab = fileStore.activeTab, !tab.isImage else { return }
                // v1.4: snapshot dulu — Apply AI bisa di-undo lewat Riwayat.
                fileStore.snapshotActiveTab(source: "Apply AI")
                tab.content += (tab.content.isEmpty ? "" : "\n") + text
                tab.isDirty = true
                fileStore.activeTab = tab
                // v0.3: Apply AI juga memicu auto-save (kalau aktif).
                fileStore.scheduleAutoSave(for: tab.id)
            }
    }
}

extension Notification.Name {
    /// Toggle Zen Mode (v1.4): ContentView menyembunyikan/menampilkan
    /// Activity Bar + Sidebar + Status Bar. Didefinisikan sekali di sini.
    static let toggleZenMode = Notification.Name("CodePad.toggleZenMode")
}
