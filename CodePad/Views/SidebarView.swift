import SwiftUI
import UIKit

/// Template isi file baru (B7) — starter yang benar, bukan Lorem.
private enum FileTemplate: String, CaseIterable, Identifiable {
    case empty = "Kosong"
    case swift = "Swift"
    case javascript = "JavaScript"
    case python = "Python"
    case html = "HTML"
    case markdown = "Markdown"
    case json = "JSON"

    var id: String { rawValue }

    var content: String {
        switch self {
        case .empty:
            return ""
        case .swift:
            return """
            import Foundation

            func greet(name: String) -> String {
                return "Halo, \\(name)!"
            }

            print(greet(name: "Yoga"))
            """
        case .javascript:
            return """
            function greet(name) {
              return `Halo, ${name}!`;
            }

            console.log(greet("Yoga"));
            """
        case .python:
            return """
            def greet(name):
                return f"Halo, {name}!"

            if __name__ == "__main__":
                print(greet("Yoga"))
            """
        case .html:
            return """
            <!DOCTYPE html>
            <html lang="id">
            <head>
              <meta charset="UTF-8">
              <meta name="viewport" content="width=device-width, initial-scale=1.0">
              <title>CodePad</title>
            </head>
            <body>
              <h1>Halo dari CodePad!</h1>
            </body>
            </html>
            """
        case .markdown:
            return """
            # Judul

            Tulis catatanmu di sini.

            - Poin pertama
            - Poin kedua
            """
        case .json:
            return """
            {
              "name": "CodePad",
              "version": "1.0.0"
            }
            """
        }
    }
}

/// VS Code Side Bar — 260pt, #252526. Switches content by Activity Bar item.
/// v0.1: Explorer is fully functional (local files). Search / Source Control
/// are honest placeholders, not fake working panels. Extensions TIDAK ADA
/// di v0.1 (roadmap v0.3) — tidak ada case Extensions di sini.
struct SidebarView: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared
    @Binding var selected: ActivityItem
    @State private var showingNewFileAlert = false
    @State private var showingNewFolderAlert = false
    @State private var showingDocumentPicker = false
    @State private var showingSingleFilePicker = false
    @State private var selectedTemplate: FileTemplate = .empty
    @State private var newName = ""
    @State private var expandedFolders: Set<UUID> = []
    @State private var searchText = ""
    // v1.9 — folder yang di-highlight dari breadcrumb (biru 2,5 detik).
    @State private var highlightedFolderID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Side Bar header — VS Code style, uppercase, 11pt.
            HStack {
                Text(selected.label.uppercased())
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(Color(white: 0.75))
                    .tracking(0.5)
                Spacer()
                if selected == .explorer {
                    // Open Folder… — ikon "folder" polos (beda dari
                    // folder.badge.plus yang dipakai buat folder baru).
                    Button { showingDocumentPicker = true } label: {
                        Image(systemName: "folder").font(.system(size: 13))
                    }
                    .help("Open Folder… — buka folder proyek dari Files")
                    // Open File… (B6) — buka satu file, bisa dari luar root.
                    Button { showingSingleFilePicker = true } label: {
                        Image(systemName: "doc").font(.system(size: 13))
                    }
                    .help("Open File… — buka satu file dari Files")
                    Button { newName = ""; selectedTemplate = .empty; showingNewFileAlert = true } label: {
                        Image(systemName: "doc.badge.plus").font(.system(size: 13))
                    }
                    Button { newName = ""; showingNewFolderAlert = true } label: {
                        Image(systemName: "folder.badge.plus").font(.system(size: 13))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .foregroundColor(Color(white: 0.75))
            .buttonStyle(.plain)

            Divider().background(Color(white: 0.2))

            switch selected {
            case .explorer:
                explorerBody
            case .search:
                SearchPanelView()
            case .sourceControl:
                placeholder(icon: "arrow.triangle.branch",
                            title: "Source Control belum tersedia di v0.1",
                            body: "Git belum di v0.1. File tetap tersimpan di folder yang sedang dibuka.")
            case .ai:
                Text("Buka panel AI lewat ikon sparkles di Activity Bar.")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.6))
                    .padding()
            case .extensions:
                ExtensionsView()
            case .outline:
                OutlineView()
            }
        }
        .frame(width: 260)
        .background(editorSettings.uiTheme.sidebarBackground)
        .alert("File baru", isPresented: $showingNewFileAlert) {
            TextField("nama.swift", text: $newName)
            // Template isi file (B7) — Menu picker di dalam alert.
            Picker("Template", selection: $selectedTemplate) {
                ForEach(FileTemplate.allCases) { template in
                    Text(template.rawValue).tag(template)
                }
            }
            .pickerStyle(.menu)
            Button("Buat") {
                if !newName.isEmpty {
                    fileStore.createFile(named: newName, content: selectedTemplate.content)
                }
            }
            Button("Batal", role: .cancel) {}
        }
        .alert("Folder baru", isPresented: $showingNewFolderAlert) {
            TextField("nama-folder", text: $newName)
            Button("Buat") { if !newName.isEmpty { fileStore.createFolder(named: newName) } }
            Button("Batal", role: .cancel) {}
        }
        .sheet(isPresented: $showingDocumentPicker) {
            DocumentPicker()
                .environmentObject(fileStore)
        }
        .sheet(isPresented: $showingSingleFilePicker) {
            SingleFilePicker()
                .environmentObject(fileStore)
        }
        // Command Palette (B6 tambahan): buka Open Folder… lewat notifikasi.
        // `.openFolderPicker` didefinisikan sekali di CommandPalette.swift —
        // jangan didefinisikan ulang di sini (duplicate symbol).
        .onReceive(NotificationCenter.default.publisher(for: .openFolderPicker)) { _ in
            showingDocumentPicker = true
        }
        // v1.9 — breadcrumb: buka folder di Explorer (expand rantai
        // folder + highlight 2,5 detik). selected dipaksa ke Explorer
        // supaya hasilnya terlihat kalau Sidebar sedang di tab lain.
        .onReceive(NotificationCenter.default.publisher(for: .expandFolderInExplorer)) { note in
            guard let path = note.userInfo?["path"] as? String else { return }
            expandFolderChain(path: path)
        }
    }

    /// Expand rantai folder menuju `path` di Explorer (v1.9, dari
    /// breadcrumb). FileItem.id dibuat baru tiap refresh, jadi rantai
    /// dicari dari rootItems saat ini berdasarkan NAMA per segmen —
    /// bukan dari id yang disimpan. Folder yang tidak ketemu (mis.
    /// sudah dihapus) diabaikan diam-diam.
    private func expandFolderChain(path: String) {
        let root = fileStore.rootURL.path
        guard path.hasPrefix(root) else { return }
        var rel = String(path.dropFirst(root.count))
        if rel.hasPrefix("/") { rel.removeFirst() }
        let parts = rel.split(separator: "/").map(String.init)
        // Root sendiri: tidak ada yang di-expand, cukup tampilkan Explorer.
        selected = .explorer
        guard !parts.isEmpty else { return }
        var items = fileStore.rootItems
        var targetID: UUID?
        for part in parts {
            guard let hit = items.first(where: { $0.isDirectory && $0.name == part }) else { return }
            expandedFolders.insert(hit.id)
            targetID = hit.id
            items = hit.children ?? []
        }
        highlightedFolderID = targetID
        // Highlight hilang sendiri setelah 2,5 detik.
        let id = targetID
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if highlightedFolderID == id { highlightedFolderID = nil }
        }
    }

    private var explorerBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Banner folder aktif (v0.2) + tombol kembali ke Documents.
            HStack(spacing: 6) {
                Image(systemName: fileStore.isExternalFolder ? "folder.fill" : "internaldrive.fill")
                    .font(.system(size: 12))
                    .foregroundColor(fileStore.isExternalFolder ? .yellow : Color(white: 0.7))
                Text(fileStore.rootName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                if fileStore.isExternalFolder {
                    Button("Close Folder") { fileStore.closeFolder() }
                        .font(.system(size: 11))
                        .foregroundColor(.blue)
                        .buttonStyle(.plain)
                        .help("Tutup folder, kembali ke Documents")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider().background(Color(white: 0.2))

            // Recent (B8) — max 5 folder terakhir, tap = coba buka lagi.
            // Kalau tidak bisa dibuka, FileStore set lastError dan Sidebar
            // membuka DocumentPicker.
            if !fileStore.recentFolders.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("RECENT")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(white: 0.55))
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                    ForEach(fileStore.recentFolders) { recent in
                        Button {
                            if !fileStore.openRecentFolder(recent) {
                                showingDocumentPicker = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.yellow)
                                Text(recent.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider().background(Color(white: 0.2))
            }

            if !fileStore.isExternalFolder {
                Text("Buka folder proyek dari Files (iCloud, On My iPad, Working Copy, USB) lewat tombol Open Folder… di atas.")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.55))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                Divider().background(Color(white: 0.2))
            }
            if let err = fileStore.lastError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(filteredItems) { item in
                        ExplorerRow(item: item, depth: 0, expanded: $expandedFolders,
                                    highlightedID: highlightedFolderID)
                    }
                    if filteredItems.isEmpty {
                        Text("Tidak ada file.")
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.55))
                            .padding()
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var filteredItems: [FileItem] {
        guard !searchText.isEmpty else { return fileStore.rootItems }
        return fileStore.rootItems.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private func placeholder(icon: String, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 28)).foregroundColor(Color(white: 0.45))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            Text(body).font(.system(size: 12)).foregroundColor(Color(white: 0.6))
        }
        .padding(16)
    }
}

/// Code Search panel (v0.3) — VS Code style: field Search + Replace,
/// toggle Aa (case sensitive) / ab (whole word) / .* (regex), hasil
/// dikelompokkan per file, tap hasil = buka file + lompat ke barisnya.
private struct SearchPanelView: View {
    @EnvironmentObject private var fileStore: FileStore
    @State private var query = ""
    @State private var replacement = ""
    @State private var caseSensitive = false
    @State private var wholeWord = false
    @State private var useRegex = false
    @State private var results: [SearchService.FileResults] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var message: String?
    @State private var isError = false

    private var options: SearchService.Options {
        SearchService.Options(caseSensitive: caseSensitive, wholeWord: wholeWord, useRegex: useRegex)
    }
    private var totalMatches: Int { results.reduce(0) { $0 + $1.matches.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Search field + toggles
            HStack(spacing: 4) {
                TextField("Search", text: $query, onCommit: runSearch)
                    .font(.system(size: 13))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .disabled(isSearching)
                toggleButton(label: "Aa", active: caseSensitive) { caseSensitive.toggle() }
                    .help("Case sensitive")
                toggleButton(label: "ab", active: wholeWord) { wholeWord.toggle() }
                    .help("Whole word")
                toggleButton(label: ".*", active: useRegex) { useRegex.toggle() }
                    .help("Regex")
            }
            .padding(.horizontal, 10).padding(.top, 10)

            // Replace field + Replace All
            HStack(spacing: 4) {
                TextField("Replace", text: $replacement)
                    .font(.system(size: 13))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                Button("Replace All") { replaceAll() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color(hex: 0x0E639C))
                    .cornerRadius(6)
                    .buttonStyle(.plain)
                    .disabled(results.isEmpty || isSearching)
                    .help("Ganti semua match di semua file")
            }
            .padding(.horizontal, 10).padding(.top, 6)

            if let msg = message {
                Text(msg)
                    .font(.system(size: 11))
                    .foregroundColor(isError ? .red : Color(white: 0.6))
                    .padding(.horizontal, 12).padding(.top, 8)
            }

            Divider().background(Color(white: 0.2)).padding(.top, 8)

            if isSearching {
                HStack {
                    ProgressView().scaleEffect(0.8)
                    Text("Mencari…").font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                }
                .padding(12)
            } else if hasSearched && results.isEmpty {
                Text("Tidak ada hasil untuk \"\(query)\".")
                    .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(12)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(results) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 6) {
                                // v1.6: ikon + warna per tipe file (dari
                                // nama file — SearchService hanya membawa
                                // nama, bukan FileItem).
                                Image(systemName: FileIcon.symbolName(forFileName: group.fileName))
                                    .font(.system(size: 11))
                                    .foregroundColor(FileIcon.color(forFileName: group.fileName))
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
                                HStack(spacing: 6) {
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
                                    Spacer()
                                    Button("Replace") { replaceOne(match) }
                                        .font(.system(size: 10))
                                        .foregroundColor(.blue)
                                        .buttonStyle(.plain)
                                        .help("Ganti match ini saja")
                                }
                                .padding(.horizontal, 10).padding(.vertical, 3)
                            }
                        }
                        Divider().background(Color(white: 0.15))
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func toggleButton(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: active ? .bold : .regular))
                .foregroundColor(active ? .white : Color(white: 0.6))
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(active ? Color(hex: 0x0E639C) : Color(hex: 0x3A3A3A))
                .cornerRadius(4)
        }
        .buttonStyle(.plain)
    }

    private func runSearch() {
        let q = query
        let opts = options
        let root = fileStore.rootURL
        guard !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            message = "Ketik dulu kata yang dicari."; isError = true; return
        }
        isSearching = true
        message = nil
        Task.detached(priority: .userInitiated) {
            do {
                let found = try SearchService.search(root: root, query: q, options: opts)
                await MainActor.run {
                    self.results = found
                    self.hasSearched = true
                    self.isSearching = false
                    let total = found.reduce(0) { $0 + $1.matches.count }
                    if total >= SearchService.maxMatches {
                        self.message = "\(total) match (dibatasi \(SearchService.maxMatches) pertama)."
                        self.isError = false
                    } else {
                        self.message = total == 0 ? nil : "\(total) match di \(found.count) file."
                        self.isError = false
                    }
                }
            } catch {
                await MainActor.run {
                    self.results = []
                    self.hasSearched = true
                    self.isSearching = false
                    self.message = error.localizedDescription
                    self.isError = true
                }
            }
        }
    }

    private func openResult(_ match: SearchService.Match) {
        let item = FileItem(url: match.fileURL, name: match.fileName,
                            isDirectory: false, children: nil)
        fileStore.openFileAtLine(item, line: match.line)
    }

    private func replaceOne(_ match: SearchService.Match) {
        guard SearchService.replace(match: match, with: replacement) else {
            message = "Gagal mengganti di \(match.fileName)."; isError = true; return
        }
        fileStore.reloadTabContent(for: match.fileURL)
        fileStore.refresh()
        message = "1 match diganti di \(match.fileName)."
        isError = false
        runSearch()
    }

    private func replaceAll() {
        let q = query
        let rep = replacement
        let opts = options
        let root = fileStore.rootURL
        Task.detached(priority: .userInitiated) {
            do {
                let outcome = try SearchService.replaceAll(root: root, query: q, replacement: rep, options: opts)
                await MainActor.run {
                    if outcome.replacements == 0 {
                        self.message = "Tidak ada yang diganti."
                        self.isError = false
                    } else {
                        self.message = "\(outcome.replacements) penggantian di \(outcome.filesChanged) file."
                        self.isError = false
                    }
                    // Muat ulang tab yang terbuka supaya isinya sinkron.
                    for group in self.results {
                        self.fileStore.reloadTabContent(for: group.fileURL)
                    }
                    self.fileStore.refresh()
                    self.runSearch()
                }
            } catch {
                await MainActor.run {
                    self.message = error.localizedDescription
                    self.isError = true
                }
            }
        }
    }
}

private struct ExplorerRow: View {
    @EnvironmentObject private var fileStore: FileStore
    let item: FileItem
    let depth: Int
    @Binding var expanded: Set<UUID>
    /// v1.9 — id folder yang di-highlight dari breadcrumb (nil = tidak ada).
    var highlightedID: UUID? = nil
    @State private var showDeleteConfirm = false
    @State private var showRenameAlert = false
    @State private var renameName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if item.isDirectory {
                    if expanded.contains(item.id) { expanded.remove(item.id) }
                    else { expanded.insert(item.id) }
                } else {
                    fileStore.openFile(item)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: item.isDirectory
                          ? (expanded.contains(item.id) ? "chevron.down" : "chevron.right")
                          : item.iconName)
                        .font(.system(size: 12))
                        // v1.6: warna ikon per tipe file (folder tetap abu).
                        .foregroundColor(item.isDirectory ? Color(white: 0.7) : item.iconColor)
                        .frame(width: 16)
                    Text(item.name)
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.leading, CGFloat(8 + depth * 14))
                .padding(.vertical, 4)
                .padding(.trailing, 8)
                .contentShape(Rectangle())
                // v1.9 — highlight biru dari breadcrumb (2,5 detik).
                .background(highlightedID == item.id ? Color.blue.opacity(0.25) : Color.clear)
            }
            .buttonStyle(.plain)
            // v1.8 — drag file ke panel AI (jadi lampiran @-mention).
            // Folder tidak bisa di-drag (panel AI menolak folder).
            // NSItemProvider dengan NSURL = URL file, dikenali drop
            // handler AIAgentPanel (UTType.fileURL).
            .onDrag {
                guard !item.isDirectory else { return NSItemProvider() }
                return NSItemProvider(object: item.url as NSURL)
            }
            .contextMenu {
                Button { renameName = item.name; showRenameAlert = true } label: {
                    Label("Rename", systemImage: "pencil")
                }
                Button { fileStore.duplicateItem(item) } label: {
                    Label("Duplicate", systemImage: "doc.on.doc")
                }
                Button { UIPasteboard.general.string = item.url.path } label: {
                    Label("Copy Path", systemImage: "doc.on.clipboard")
                }
                Button(role: .destructive) { showDeleteConfirm = true } label: {
                    Label("Hapus", systemImage: "trash")
                }
            }
            .alert("Rename \(item.name)", isPresented: $showRenameAlert) {
                TextField("Nama baru", text: $renameName)
                Button("Rename") {
                    if !renameName.isEmpty { fileStore.renameItem(item, to: renameName) }
                }
                Button("Batal", role: .cancel) {}
            }
            .alert("Hapus \(item.name)?", isPresented: $showDeleteConfirm) {
                Button("Hapus", role: .destructive) { fileStore.deleteItem(item) }
                Button("Batal", role: .cancel) {}
            }
            if item.isDirectory, expanded.contains(item.id), let kids = item.children {
                ForEach(kids) { child in
                    ExplorerRow(item: child, depth: depth + 1, expanded: $expanded,
                                highlightedID: highlightedID)
                }
            }
        }
    }
}

extension Notification.Name {
    /// Buka folder di Explorer dari breadcrumb (v1.9): userInfo ["path": String].
    /// Didefinisikan sekali di sini — jangan didefinisikan ulang di file lain.
    static let expandFolderInExplorer = Notification.Name("CodePad.expandFolderInExplorer")
}
