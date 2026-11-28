import Foundation
import Combine

/// Local file system for CodePad v0.1.
/// Root = app sandbox Documents folder. All reads/writes are local —
/// no server, no iCloud, no code-server needed for editing files.
final class FileStore: ObservableObject {
    @Published var rootItems: [FileItem] = []
    @Published var openTabs: [EditorTab] = []
    @Published var activeTabID: UUID?
    @Published var lastError: String?

    let rootURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.rootURL = docs
        seedSampleFilesIfNeeded()
        refresh()
    }

    var activeTab: EditorTab? {
        get { openTabs.first { $0.id == activeTabID } }
        set {
            guard let tab = newValue,
                  let idx = openTabs.firstIndex(where: { $0.id == tab.id }) else { return }
            openTabs[idx] = tab
        }
    }

    // MARK: - Tree

    func refresh() {
        rootItems = loadChildren(of: rootURL)
    }

    private func loadChildren(of url: URL) -> [FileItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        let sorted = urls.sorted {
            let aDir = (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let bDir = (try? $1.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if aDir != bDir { return aDir && !bDir }
            return $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased()
        }
        return sorted.map { u in
            let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return FileItem(url: u, name: u.lastPathComponent, isDirectory: isDir,
                            children: isDir ? loadChildren(of: u) : nil)
        }
    }

    // MARK: - Open / save / close

    func openFile(_ item: FileItem) {
        if let existing = openTabs.first(where: { $0.file.url == item.url }) {
            activeTabID = existing.id
            return
        }
        let content = (try? String(contentsOf: item.url, encoding: .utf8)) ?? ""
        let tab = EditorTab(file: item, content: content)
        openTabs.append(tab)
        activeTabID = tab.id
    }

    func saveActiveTab() {
        guard var tab = activeTab else { return }
        do {
            try tab.content.write(to: tab.file.url, atomically: true, encoding: .utf8)
            tab.isDirty = false
            activeTab = tab
        } catch {
            lastError = "Gagal menyimpan \(tab.file.name): \(error.localizedDescription)"
        }
    }

    /// Cmd+S handler — called from ContentView keyboard shortcut.
    func saveActiveTabCommand() { saveActiveTab() }

    func updateActiveTabContent(_ text: String) {
        guard var tab = activeTab else { return }
        if tab.content != text {
            tab.content = text
            tab.isDirty = true
            activeTab = tab
        }
    }

    func closeTab(_ tab: EditorTab) {
        openTabs.removeAll { $0.id == tab.id }
        if activeTabID == tab.id { activeTabID = openTabs.last?.id }
    }

    // MARK: - Create / delete

    @discardableResult
    func createFile(named name: String, in folder: URL? = nil) -> Bool {
        let dir = folder ?? rootURL
        let url = dir.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            lastError = "File \(name) sudah ada."; return false
        }
        do {
            try "".write(to: url, atomically: true, encoding: .utf8)
            refresh()
            return true
        } catch {
            lastError = error.localizedDescription; return false
        }
    }

    @discardableResult
    func createFolder(named name: String, in folder: URL? = nil) -> Bool {
        let dir = folder ?? rootURL
        let url = dir.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            refresh()
            return true
        } catch {
            lastError = error.localizedDescription; return false
        }
    }

    func deleteItem(_ item: FileItem) {
        do {
            try FileManager.default.removeItem(at: item.url)
            openTabs.removeAll { $0.file.url == item.url }
            if activeTabID == nil || !openTabs.contains(where: { $0.id == activeTabID }) {
                activeTabID = openTabs.last?.id
            }
            refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Samples (first launch only)

    private func seedSampleFilesIfNeeded() {
        let fm = FileManager.default
        let marker = rootURL.appendingPathComponent("README.md")
        guard !fm.fileExists(atPath: marker.path) else { return }
        let samples: [(String, String)] = [
            ("README.md", """
            # CodePad — Sample Project

            Selamat datang di CodePad v0.1 — clone tampilan VS Code untuk iPad.

            - Explorer di kiri, editor Monaco di tengah, AI Agent di kanan.
            - Buka `main.swift` atau `app.js`, edit, lalu Cmd+S untuk menyimpan.
            - Atur 9router di panel AI (ikon sparkles) atau Settings (Cmd+,).
            - Terminal di v0.1 masih placeholder — butuh server/laptop.
            """),
            ("main.swift", """
            import Foundation

            // CodePad v0.1 — sample Swift file
            // Edit di Monaco, Cmd+S untuk menyimpan ke Documents.

            func greet(name: String) -> String {
                return "Halo, \\(name)! Selamat ngoding di iPad."
            }

            print(greet(name: "Yoga"))
            """),
            ("app.js", """
            // CodePad v0.1 — sample JavaScript file
            // Coba tanya AI Agent: "jelaskan file ini" atau
            // "buatkan fungsi sorting di file ini".

            function greet(name) {
              return `Halo, ${name}! Selamat ngoding di iPad.`;
            }

            console.log(greet("Yoga"));
            """),
        ]
        for (name, text) in samples {
            try? text.write(to: rootURL.appendingPathComponent(name),
                            atomically: true, encoding: .utf8)
        }
    }
}
