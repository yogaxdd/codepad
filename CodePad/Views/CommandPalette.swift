import SwiftUI

/// Command Palette — Cmd+P (VS Code style). Three modes, picked by the query:
/// - empty: real commands + file search.
/// - ">…": command mode — only commands, filtered by the text after ">".
/// - ":N": go-to-line mode — jump to line N of the active file.
/// Plain text: file search by name (as before).
/// Presented as a centered overlay in ContentView.
struct CommandPalette: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var queryFocused: Bool

    // MARK: - Contract keys (shared with the other v1.0 agents — exact keys)

    private enum Keys {
        static let wordWrap = "codepad.editor.wordWrap"   // Bool, default true
        static let minimap = "codepad.editor.minimap"     // Bool, default true
        static let theme = "codepad.editor.theme"         // String, default "vs-dark"
    }

    private static let themes = ["vs-dark", "vs", "monokai", "solarized-dark"]

    private func boolDefault(_ key: String, _ def: Bool) -> Bool {
        // bool(forKey:) returns false for a never-set key — the contract
        // default is true, so "no key yet" must read as the default.
        UserDefaults.standard.object(forKey: key) == nil
            ? def
            : UserDefaults.standard.bool(forKey: key)
    }

    private var currentTheme: String {
        UserDefaults.standard.string(forKey: Keys.theme) ?? "vs-dark"
    }

    private func prettyTheme(_ raw: String) -> String {
        switch raw {
        case "vs-dark": return "Dark+"
        case "vs": return "Light"
        case "monokai": return "Monokai"
        case "solarized-dark": return "Solarized Dark"
        default: return raw
        }
    }

    // MARK: - Files

    private var allFiles: [FileItem] {
        func flatten(_ items: [FileItem]) -> [FileItem] {
            items.flatMap { item in
                item.isDirectory ? flatten(item.children ?? []) : [item]
            }
        }
        return flatten(fileStore.rootItems)
    }

    private var filteredFiles: [FileItem] {
        guard !query.isEmpty, !isCommandMode, !isGoToLineMode else {
            return query.isEmpty ? allFiles : []
        }
        return allFiles.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    // MARK: - Modes

    private var isCommandMode: Bool {
        query.isEmpty || query.hasPrefix(">")
    }

    private var isGoToLineMode: Bool {
        query.hasPrefix(":")
    }

    private var commandFilter: String {
        query.hasPrefix(">") ? String(query.dropFirst()).trimmingCharacters(in: .whitespaces) : ""
    }

    /// Line number typed after ":", nil when missing / not a number.
    private var goToLineNumber: Int? {
        guard isGoToLineMode else { return nil }
        let digits = query.dropFirst().trimmingCharacters(in: .whitespaces)
        guard let n = Int(digits), n >= 1 else { return nil }
        return n
    }

    // MARK: - Real commands (every row does something, then closes)

    private struct PaletteCommand: Identifiable {
        let id: String
        let title: String
        let icon: String
        let keywords: String
        let action: () -> Void
    }

    private var commands: [PaletteCommand] {
        let wordWrapOn = boolDefault(Keys.wordWrap, true)
        let minimapOn = boolDefault(Keys.minimap, true)
        return [
            PaletteCommand(
                id: "save", title: "Simpan file aktif (Cmd+S)",
                icon: "square.and.arrow.down", keywords: "save simpan",
                action: { [self] in fileStore.saveActiveTab(); isPresented = false }
            ),
            PaletteCommand(
                id: "saveall", title: "Simpan SEMUA file (Cmd+Shift+S)",
                icon: "square.and.arrow.down.on.square", keywords: "save all simpan semua",
                action: { [self] in fileStore.saveAllTabs(); isPresented = false }
            ),
            PaletteCommand(
                id: "rename", title: "Rename File Aktif (F2)",
                icon: "pencil", keywords: "rename ganti nama file",
                action: {
                    NotificationCenter.default.post(name: .showRenameFile, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "recent", title: "Open Recent… (Cmd+R)",
                icon: "clock", keywords: "recent terakhir dibuka riwayat",
                action: {
                    NotificationCenter.default.post(name: .showRecent, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "intellisense", title: "Toggle IntelliSense — \(EditorSettings.shared.intelliSense ? "ON" : "OFF")",
                icon: "text.cursor", keywords: "intellisense saran kode autocomplete suggest",
                action: { [self] in
                    EditorSettings.shared.intelliSense.toggle()
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "triggersuggest", title: "Trigger Suggest — tampilkan saran IntelliSense",
                icon: "lightbulb", keywords: "suggest saran intellisense popup kode",
                action: {
                    NotificationCenter.default.post(name: .triggerSuggest, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "problems", title: "Toggle Problems — masalah file aktif",
                icon: "exclamationmark.circle", keywords: "problems masalah error warning diagnostic",
                action: {
                    NotificationCenter.default.post(name: .toggleProblems, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "zoomin", title: "Zoom In — perbesar font (Cmd+=)",
                icon: "plus.magnifyingglass", keywords: "zoom in perbesar font besar",
                action: { [self] in
                    EditorSettings.shared.zoomIn()
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "zoomout", title: "Zoom Out — perkecil font (Cmd+-)",
                icon: "minus.magnifyingglass", keywords: "zoom out perkecil font kecil",
                action: { [self] in
                    EditorSettings.shared.zoomOut()
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "zoomreset", title: "Reset Zoom — font kembali 14 (Cmd+0)",
                icon: "arrow.counterclockwise", keywords: "zoom reset font normal 14",
                action: { [self] in
                    EditorSettings.shared.resetZoom()
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "settings", title: "Buka Settings 9router (Cmd+,)",
                icon: "gearshape", keywords: "settings pengaturan",
                action: {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "goto", title: "Go to Line… (Cmd+G)",
                icon: "arrow.down.to.line", keywords: "goto line baris",
                action: {
                    // v1.5: buka sheet Go to Line (bukan mode ":N" lagi —
                    // mode ":N" di palette tetap jalan sebagai alternatif).
                    NotificationCenter.default.post(name: .showGoToLine, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "gotosymbol", title: "Go to Symbol… (Ctrl+Shift+O)",
                icon: "list.bullet", keywords: "symbol simbol outline fungsi class def heading",
                action: {
                    // v1.6: sheet daftar simbol file aktif (OutlineService).
                    NotificationCenter.default.post(name: .showGoToSymbol, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "closetab", title: "Close Tab (Cmd+W)",
                icon: "xmark", keywords: "close tutup tab",
                action: { [self] in
                    // v1.6: tutup tab aktif (dirty disimpan dulu, sama
                    // seperti tombol X); tab terakhir → Welcome page.
                    fileStore.closeActiveTab()
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "split", title: "Split Editor Right — dua file berdampingan",
                icon: "sidebar.squares.right", keywords: "split editor kanan dua file kolom",
                action: {
                    NotificationCenter.default.post(name: .toggleSplitEditor, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "wordwrap", title: "Toggle Word Wrap — \(wordWrapOn ? "ON" : "OFF")",
                icon: "text.wrap", keywords: "wrap wordwrap baris",
                action: { [self] in
                    UserDefaults.standard.set(!wordWrapOn, forKey: Keys.wordWrap)
                    EditorSettings.shared.wordWrap = !wordWrapOn
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "minimap", title: "Toggle Minimap — \(minimapOn ? "ON" : "OFF")",
                icon: "map", keywords: "minimap peta mini",
                action: { [self] in
                    UserDefaults.standard.set(!minimapOn, forKey: Keys.minimap)
                    EditorSettings.shared.showMinimap = !minimapOn
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "theme", title: "Change Theme — saat ini: \(prettyTheme(currentTheme))",
                icon: "paintpalette", keywords: "theme tema warna dark light",
                action: { [self] in
                    let idx = Self.themes.firstIndex(of: currentTheme) ?? 0
                    let next = Self.themes[(idx + 1) % Self.themes.count]
                    UserDefaults.standard.set(next, forKey: Keys.theme)
                    EditorSettings.shared.themeId = next
                    ExtensionSettings.shared.themeId = next
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "newfile", title: "New File (Untitled.swift)",
                icon: "doc.badge.plus", keywords: "new file baru untitled",
                action: { [self] in createUntitledFile() }
            ),
            PaletteCommand(
                id: "openfolder", title: "Open Folder…",
                icon: "folder.badge.plus", keywords: "open folder buka",
                action: {
                    NotificationCenter.default.post(name: .openFolderPicker, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "aipanel", title: "Toggle AI Panel",
                icon: "sparkles", keywords: "ai panel agent",
                action: {
                    NotificationCenter.default.post(name: .toggleAIPanel, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "terminal", title: "Buka / Tutup Terminal",
                icon: "terminal", keywords: "terminal console run",
                action: {
                    NotificationCenter.default.post(name: .toggleTerminal, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "runfile", title: "Run File Aktif (.js / .py)",
                icon: "play.fill", keywords: "run jalankan file node python",
                action: {
                    NotificationCenter.default.post(name: .runActiveFile, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "terminalmode", title: "Beralih Mode Terminal — saat ini: \(TerminalSettings.shared.mode.displayName)",
                icon: "arrow.triangle.2.circlepath", keywords: "mode terminal lokal remote vps",
                action: {
                    // v1.3: 3 mode — Lokal (JS) → Lokal (Python) → Remote (VPS) → kembali.
                    TerminalSettings.shared.mode = {
                        switch TerminalSettings.shared.mode {
                        case .local: return .localPython
                        case .localPython: return .remote
                        case .remote: return .local
                        }
                    }()
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "golive", title: "Go Live — jalankan Live Server untuk file HTML aktif",
                icon: "play.circle.fill", keywords: "go live run server preview html",
                action: {
                    NotificationCenter.default.post(name: .goLive, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "stoplive", title: "Stop Live Server",
                icon: "stop.circle", keywords: "stop live server preview",
                action: {
                    NotificationCenter.default.post(name: .stopLiveServer, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "format", title: "Format Document (Cmd+Shift+F)",
                icon: "paintbrush", keywords: "format document rapikan kode",
                action: {
                    NotificationCenter.default.post(name: .formatDocument, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "mdpreview", title: "Toggle Markdown Preview",
                icon: "eye", keywords: "markdown preview md render",
                action: {
                    NotificationCenter.default.post(name: .toggleMarkdownPreview, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "history", title: "Lihat Riwayat File — pulihkan sebelum perubahan AI",
                icon: "clock.arrow.circlepath", keywords: "riwayat history undo pulihkan snapshot",
                action: {
                    NotificationCenter.default.post(name: .showFileHistory, object: nil)
                    isPresented = false
                }
            ),
            PaletteCommand(
                id: "zen", title: "Toggle Zen Mode — editor fullscreen",
                icon: "arrow.up.left.and.arrow.down.right", keywords: "zen fokus fullscreen sembunyikan panel",
                action: {
                    NotificationCenter.default.post(name: .toggleZenMode, object: nil)
                    isPresented = false
                }
            ),
        ]
    }

    private var visibleCommands: [PaletteCommand] {
        guard isCommandMode else { return [] }
        let filter = commandFilter
        guard !filter.isEmpty else { return commands }
        return commands.filter {
            $0.title.localizedCaseInsensitiveContains(filter)
                || $0.keywords.localizedCaseInsensitiveContains(filter)
        }
    }

    // MARK: - Actions

    private func createUntitledFile() {
        // v1.6: logika pindah ke FileStore.createUntitledFile (dipakai
        // juga tombol "New File" di Welcome page) — satu sumber.
        _ = fileStore.createUntitledFile()
        isPresented = false
    }

    private func jumpToLine(_ line: Int) {
        guard let tab = fileStore.activeTab, !tab.isImage else { return }
        let totalLines = max(1, tab.content.components(separatedBy: "\n").count)
        // openFileAtLine activates the (already open) tab, sets
        // pendingJumpLine (consumed once by MonacoWebView) and the cursor.
        fileStore.openFileAtLine(tab.file, line: min(line, totalLines))
        isPresented = false
    }

    private func handleSubmit() {
        if let line = goToLineNumber { jumpToLine(line); return }
        if query.hasPrefix(">"), let first = visibleCommands.first {
            first.action(); return
        }
        if let first = filteredFiles.first {
            fileStore.openFile(first)
            isPresented = false
        }
    }

    // MARK: - View

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: isGoToLineMode ? "textformat.123" : "magnifyingglass")
                    .foregroundColor(Color(white: 0.6))
                TextField("Ketik nama file, \">\" perintah, atau \":12\" ke baris…", text: $query)
                    .font(.system(size: 14))
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .focused($queryFocused)
                    .onSubmit(handleSubmit)
                Button { isPresented = false } label: {
                    Image(systemName: "xmark").foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            Divider().background(Color(white: 0.2))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if isGoToLineMode {
                        goToLineSection
                    } else {
                        if isCommandMode {
                            ForEach(visibleCommands) { cmd in
                                commandRow(title: cmd.title, icon: cmd.icon, action: cmd.action)
                            }
                            if !visibleCommands.isEmpty, !filteredFiles.isEmpty {
                                Divider().background(Color(white: 0.2))
                            }
                            if visibleCommands.isEmpty {
                                Text("Tidak ada perintah yang cocok.")
                                    .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(12)
                            }
                        }
                        // v1.8 — seksi Recent saat query kosong: file
                        // terakhir dibuka (maks 5), tap = buka. Sama
                        // seperti sheet Recent (Cmd+R), tapi tanpa sheet.
                        if query.isEmpty, !fileStore.recentFiles.isEmpty {
                            Divider().background(Color(white: 0.2))
                            Text("RECENT")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(white: 0.5))
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                            ForEach(fileStore.recentFiles.prefix(5)) { recent in
                                Button {
                                    let item = FileItem(url: URL(fileURLWithPath: recent.path),
                                                        name: recent.name,
                                                        isDirectory: false, children: nil)
                                    fileStore.openFile(item)
                                    isPresented = false
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "clock").font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                                        Text(recent.name).font(.system(size: 13)).foregroundColor(.white)
                                        Spacer()
                                        Text(URL(fileURLWithPath: recent.path).deletingLastPathComponent().lastPathComponent)
                                            .font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        ForEach(Array(filteredFiles.prefix(20).enumerated()), id: \.element.id) { idx, file in
                            Button {
                                fileStore.openFile(file)
                                isPresented = false
                            } label: {
                                HStack(spacing: 8) {
                                    // v1.6: warna ikon per tipe file.
                                    Image(systemName: file.iconName).font(.system(size: 12)).foregroundColor(file.iconColor)
                                    Text(file.name).font(.system(size: 13)).foregroundColor(.white)
                                    Spacer()
                                    Text(file.url.deletingLastPathComponent().lastPathComponent)
                                        .font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                                }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(idx == selectedIndex ? Color(hex: 0x37373D) : Color.clear)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if filteredFiles.isEmpty, !isCommandMode {
                            Text("Tidak ada file yang cocok.")
                                .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(12)
                        }
                    }
                }
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 560)
        .background(editorSettings.uiTheme.panelBackground)
        .cornerRadius(10)
        .shadow(radius: 24)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(white: 0.25), lineWidth: 1))
        .onAppear { queryFocused = true }
    }

    private var goToLineSection: some View {
        Group {
            if let tab = fileStore.activeTab, !tab.isImage {
                if let line = goToLineNumber {
                    let totalLines = max(1, tab.content.components(separatedBy: "\n").count)
                    Button { jumpToLine(line) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.to.line").font(.system(size: 12)).foregroundColor(.blue)
                            Text("Go to Line \(line) — \(tab.file.name) (\(totalLines) baris)")
                                .font(.system(size: 13)).foregroundColor(.white)
                            Spacer()
                            Text("Enter ↵").font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Ketik nomor baris, contoh: :12 — Enter untuk lompat.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(12)
                }
            } else {
                Text("Tidak ada file teks aktif untuk Go to Line.")
                    .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(12)
            }
        }
    }

    private func commandRow(title: String, icon: String = "chevron.right", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                Text(title).font(.system(size: 13)).foregroundColor(.white)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Notification names owned by the Command Palette (defined once, here).
/// - `.openFolderPicker`: Sidebar listens and presents its DocumentPicker.
/// - `.toggleAIPanel`: ContentView listens and toggles `showAIPanel`.
extension Notification.Name {
    static let openFolderPicker = Notification.Name("CodePad.openFolderPicker")
    static let toggleAIPanel = Notification.Name("CodePad.toggleAIPanel")
}
