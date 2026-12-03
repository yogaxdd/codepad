import SwiftUI

/// Root layout — VS Code Dark+ workbench, iPad landscape-first:
/// [Activity Bar 48] [Sidebar 260] [Editor + Terminal] [AI Panel 320?]
/// [Status Bar 24, biru #007ACC]
struct ContentView: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var liveServer: LiveServer
    @State private var activity: ActivityItem = .explorer
    @State private var showAIPanel = false
    @State private var showTerminal = false
    @State private var showCommandPalette = false
    @State private var showSettings = false
    @State private var showLivePreview = false
    // v1.4: Markdown Preview (panel kanan) + Riwayat File (sheet) + Zen.
    @State private var showMarkdownPreview = false
    @State private var showHistory = false
    @State private var showZen = false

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
            EditorView()
            if showTerminal {
                Divider().background(Color(white: 0.15))
                TerminalPanel()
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

    var body: some View {
        VStack(spacing: 0) {
            // v1.4.1: workbench dipisah ke computed property sendiri —
            // body yang satu ekspresi raksasa bikin compiler Swift
            // "unable to type-check in reasonable time" (build v1.4 gagal).
            workbench
            // Zen Mode (v1.4): sembunyikan Status Bar juga.
            if !showZen {
                StatusBar()
            }
        }
        // Tombol keluar Zen (v1.4): pill kecil di pojok kanan atas —
        // kalau tidak ada ini, user tidak bisa keluar tanpa Command Palette.
        .overlay(alignment: .topTrailing) {
            if showZen {
                Button("Keluar Zen") {
                    showZen = false
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.black.opacity(0.6))
                .cornerRadius(14)
                .buttonStyle(.plain)
                .padding(10)
            }
        }
        .background(Color(hex: 0x1E1E1E))
        .overlay {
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
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showHistory) { HistoryView() }
        .onReceive(NotificationCenter.default.publisher(for: .toggleMarkdownPreview)) { _ in
            showMarkdownPreview.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showFileHistory)) { _ in
            showHistory = true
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
        .onReceive(NotificationCenter.default.publisher(for: .runActiveFile)) { _ in
            // v1.2: buka panel terminal dulu (TerminalPanel hanya menerima
            // notifikasi saat ter-mount), baru minta eksekusi file aktif.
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
            goLive()
        }
        .onReceive(NotificationCenter.default.publisher(for: .stopLiveServer)) { _ in
            liveServer.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .insertSnippet)) { note in
            // v1.0: Snippet Pack — sisipkan snippet di akhir file aktif
            // (fallback yang sama seperti Apply AI; Monaco insert-at-cursor
            // tidak bisa dipanggil dari sini karena WKWebView milik EditorView).
            guard let text = note.userInfo?["text"] as? String else { return }
            guard var tab = fileStore.activeTab, !tab.isImage else { return }
            tab.content += (tab.content.isEmpty ? "" : "\n") + text
            tab.isDirty = true
            fileStore.activeTab = tab
            fileStore.scheduleAutoSave(for: tab.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .applyAIToEditor)) { note in
            // v0.1: "Apply ke editor" appends the AI reply to the active tab.
            // The Monaco bridge itself inserts at cursor when the editor is
            // focused; appending to the tab content is the reliable fallback
            // and is what the user sees saved on Cmd+S.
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
        .onAppear {
            // First launch: open the sample README so the editor is not empty.
            if fileStore.openTabs.isEmpty,
               let readme = fileStore.rootItems.first(where: { $0.name == "README.md" }) {
                fileStore.openFile(readme)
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

extension Notification.Name {
    /// Toggle Zen Mode (v1.4): ContentView menyembunyikan/menampilkan
    /// Activity Bar + Sidebar + Status Bar. Didefinisikan sekali di sini.
    static let toggleZenMode = Notification.Name("CodePad.toggleZenMode")
}
