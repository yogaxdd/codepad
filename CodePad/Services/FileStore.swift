import Foundation
import Combine

/// Local file system for CodePad v0.2.
/// Root default = app sandbox Documents folder, TAPI bisa diganti lewat
/// "Open Folder…" — folder apa pun yang dipilih pengguna dari Files app
/// (iCloud Drive, On My iPad, Working Copy, USB, dsb).
///
/// iOS tidak mengizinkan app membaca filesystem sembarangan seperti VS Code
/// desktop. Cara resmi Apple: UIDocumentPicker pilih folder, akses
/// security-scoped, simpan bookmark ke UserDefaults supaya folder tetap
/// bisa dibuka lagi setelah app di-restart. Semua edit/save menulis
/// LANGSUNG ke file asli di folder yang dibuka — bukan copy.
final class FileStore: ObservableObject {
    @Published var rootItems: [FileItem] = []
    @Published var openTabs: [EditorTab] = []
    @Published var activeTabID: UUID?
    @Published var lastError: String?
    /// Baris yang harus di-reveal di Monaco setelah file dibuka dari
    /// Code Search (v0.3). Dikonsumsi sekali oleh EditorView/MonacoWebView.
    @Published var pendingJumpLine: Int?
    /// Auto-save (v0.3): ON default. Ketikan berhenti 1 detik → tab
    /// aktif tersimpan otomatis, dot dirty hilang. Bisa dimatikan di Settings.
    @Published var autoSaveEnabled: Bool {
        didSet { UserDefaults.standard.set(autoSaveEnabled, forKey: Self.autoSaveKey) }
    }
    private static let autoSaveKey = "codepad.autoSave"
    private var autoSaveWorkItem: DispatchWorkItem?
    /// Root aktif — bisa Documents (sandbox) atau folder eksternal.
    @Published var rootURL: URL
    /// Nama folder aktif, ditampilkan di header Explorer.
    @Published var rootName: String = "Documents"
    /// true kalau root saat ini folder eksternal (bukan Documents).
    @Published var isExternalFolder: Bool = false

    /// Folder eksternal yang sedang diakses (security-scoped). Nil kalau
    /// root = Documents. Harus di-stop sebelum diganti / ditutup.
    private var scopedFolderURL: URL?

    private static let bookmarkKey = "codepad.folderBookmark"
    /// Kedalaman maksimum tree Explorer — melindungi dari folder yang
    /// sangat dalam / symlink loop yang bikin UI freeze.
    private static let maxTreeDepth = 8
    /// Batas item per folder saat listing — folder raksasa tetap kebuka
    /// tanpa membekukan UI; sisanya bisa dibuka lewat subfolder.
    private static let maxItemsPerFolder = 1000

    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    init() {
        // Auto-save default ON: UserDefaults.bool return false kalau key
        // belum pernah diset, jadi "belum ada key" = true.
        if UserDefaults.standard.object(forKey: Self.autoSaveKey) == nil {
            self.autoSaveEnabled = true
        } else {
            self.autoSaveEnabled = UserDefaults.standard.bool(forKey: Self.autoSaveKey)
        }
        self.rootURL = Self.documentsURL
        // Coba pulihkan folder yang terakhir dibuka (bookmark).
        // Kalau gagal / tidak ada bookmark → fallback ke Documents.
        if !restoreOpenedFolder() {
            self.rootURL = Self.documentsURL
            self.rootName = "Documents"
            self.isExternalFolder = false
            seedSampleFilesIfNeeded()
        }
        refresh()
    }

    deinit {
        autoSaveWorkItem?.cancel()
        scopedFolderURL?.stopAccessingSecurityScopedResource()
    }

    var activeTab: EditorTab? {
        get { openTabs.first { $0.id == activeTabID } }
        set {
            guard let tab = newValue,
                  let idx = openTabs.firstIndex(where: { $0.id == tab.id }) else { return }
            openTabs[idx] = tab
        }
    }

    // MARK: - Open Folder (v0.2)
    // NOTE iOS: .withSecurityScope is macOS-only (unavailable in iOS, build
    // v0.2 gagal karenanya). Di iOS bookmark dibuat tanpa opsi itu — URL
    // hasil resolve tetap security-scoped karena asalnya dari DocumentPicker,
    // dan startAccessingSecurityScopedResource() tetap wajib dipanggil.

    /// Buka folder dari UIDocumentPicker. Mulai akses security-scoped,
    /// simpan bookmark supaya bisa dipulihkan saat restart, ganti root,
    /// tutup semua tab lama (tab lama menunjuk file di folder lama).
    func openFolder(url: URL) {
        let fm = FileManager.default
        // Folder harus benar-benar ada dan berupa direktori.
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey]),
              values.isDirectory == true,
              fm.fileExists(atPath: url.path) else {
            lastError = "Folder tidak bisa dibuka: \(url.lastPathComponent)"
            return
        }
        // Simpan tab yang kotor dulu (best-effort) sebelum menutup semua tab.
        saveAllDirtyTabs()
        closeAllTabs()
        // Lepas akses ke folder eksternal lama, kalau ada.
        stopScopedAccess()

        // Mulai akses security-scoped ke folder baru.
        let scoped = url.startAccessingSecurityScopedResource()
        if !scoped {
            // Folder sandbox sendiri (mis. Documents) tidak butuh scoped
            // access — tetap bisa dipakai, tapi bookmark tidak disimpan.
            lastError = nil
        } else {
            scopedFolderURL = url
        }

        // Simpan bookmark security-scoped untuk restore saat restart.
        // Kalau bookmark gagal dibuat, folder tetap dipakai untuk sesi ini.
        if scoped {
            do {
                let bookmark = try url.bookmarkData(
                    options: [],
                    includingResourceValuesForKeys: nil, relativeTo: nil)
                UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
            } catch {
                lastError = "Folder dibuka, tapi tidak bisa disimpan untuk sesi berikutnya: \(error.localizedDescription)"
            }
        }

        rootURL = url
        rootName = url.lastPathComponent.isEmpty ? "Documents" : url.lastPathComponent
        isExternalFolder = !isSameURL(url, Self.documentsURL)
        // Jangan seed sample ke folder orang — sample hanya untuk Documents.
        refresh()
    }

    /// Pulihkan folder terakhir dari bookmark UserDefaults.
    /// Return true kalau berhasil; false → pemanggil fallback ke Documents.
    @discardableResult
    func restoreOpenedFolder() -> Bool {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
            return false
        }
        var isStale = false
        do {
            let url = try URL(resolvingBookmarkData: data,
                              options: [],
                              relativeTo: nil, bookmarkDataIsStale: &isStale)
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey]),
                  values.isDirectory == true,
                  FileManager.default.fileExists(atPath: url.path) else {
                // Bookmark basi / folder sudah dihapus / dicabut.
                UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
                return false
            }
            guard url.startAccessingSecurityScopedResource() else { return false }
            scopedFolderURL = url
            rootURL = url
            rootName = url.lastPathComponent.isEmpty ? "Documents" : url.lastPathComponent
            isExternalFolder = !isSameURL(url, Self.documentsURL)
            // Bookmark basi: buat ulang supaya tidak basi lagi.
            if isStale {
                if let fresh = try? url.bookmarkData(
                    options: [],
                    includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
                }
            }
            return true
        } catch {
            UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
            return false
        }
    }

    /// Tutup folder eksternal, kembali ke Documents (sandbox).
    func closeFolder() {
        saveAllDirtyTabs()
        closeAllTabs()
        stopScopedAccess()
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        rootURL = Self.documentsURL
        rootName = "Documents"
        isExternalFolder = false
        seedSampleFilesIfNeeded()
        refresh()
    }

    private func stopScopedAccess() {
        scopedFolderURL?.stopAccessingSecurityScopedResource()
        scopedFolderURL = nil
    }

    private func isSameURL(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.path == b.standardizedFileURL.path
    }

    private func closeAllTabs() {
        openTabs.removeAll()
        activeTabID = nil
    }

    private func saveAllDirtyTabs() {
        for var tab in openTabs where tab.isDirty && !tab.isImage {
            do {
                try tab.content.write(to: tab.file.url, atomically: true, encoding: .utf8)
                tab.isDirty = false
                if let idx = openTabs.firstIndex(where: { $0.id == tab.id }) {
                    openTabs[idx] = tab
                }
            } catch {
                // Jangan gagalkan open/close folder gara-gara satu file
                // tidak bisa disimpan — catat saja.
                lastError = "Gagal menyimpan \(tab.file.name): \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Tree

    func refresh() {
        rootItems = loadChildren(of: rootURL, depth: 0)
    }

    private func loadChildren(of url: URL, depth: Int) -> [FileItem] {
        let fm = FileManager.default
        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles])
        } catch {
            // Folder tidak bisa dibaca (permission / iCloud belum
            // ter-download / dicabut) — jangan crash, tampilkan kosong.
            return []
        }
        let sorted = urls.sorted {
            let aDir = (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let bDir = (try? $1.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if aDir != bDir { return aDir && !bDir }
            return $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased()
        }
        var items: [FileItem] = []
        items.reserveCapacity(min(sorted.count, Self.maxItemsPerFolder))
        for u in sorted.prefix(Self.maxItemsPerFolder) {
            guard let values = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
                continue // Item gagal dibaca — skip, jangan crash.
            }
            // Jangan ikuti symlink direktori — bisa loop / keluar sandbox.
            if values.isSymbolicLink == true && values.isDirectory == true { continue }
            let isDir = values.isDirectory ?? false
            let children: [FileItem]? = isDir
                ? (depth < Self.maxTreeDepth ? loadChildren(of: u, depth: depth + 1) : [])
                : nil
            items.append(FileItem(url: u, name: u.lastPathComponent,
                                  isDirectory: isDir, children: children))
        }
        return items
    }

    // MARK: - Open / save / close

    func openFile(_ item: FileItem) {
        if let existing = openTabs.first(where: { $0.file.url == item.url }) {
            activeTabID = existing.id
            return
        }
        // v0.3.1: gambar dibuka sebagai preview, BUKAN dipaksa jadi teks.
        // String(contentsOf:) pada PNG selalu gagal dan dulu menghasilkan
        // tab kosong + error merah — sekarang jadi tab preview gambar.
        if item.isImage {
            let size = (try? FileManager.default.attributesOfItem(atPath: item.url.path)[.size] as? Int64) ?? 0
            if let data = try? Data(contentsOf: item.url), !data.isEmpty {
                var tab = EditorTab(file: item, content: "")
                tab.isImage = true
                tab.fileSize = size
                openTabs.append(tab)
                activeTabID = tab.id
            } else {
                lastError = "Tidak bisa membaca gambar \(item.name) (file kosong / belum ter-download dari iCloud)."
            }
            return
        }
        do {
            let content = try String(contentsOf: item.url, encoding: .utf8)
            let tab = EditorTab(file: item, content: content)
            openTabs.append(tab)
            activeTabID = tab.id
        } catch {
            // Fallback: teks non-UTF-8 (mis. Latin-1) tanpa byte NUL.
            if let data = try? Data(contentsOf: item.url),
               !data.prefix(8192).contains(0),
               let content = String(data: data, encoding: .isoLatin1) {
                let tab = EditorTab(file: item, content: content)
                openTabs.append(tab)
                activeTabID = tab.id
                return
            }
            // File biner / belum ter-download dari iCloud / permission:
            // v0.3.1 JANGAN buka tab kosong diam-diam — beri error jelas
            // dan jangan buat tab, supaya editor tidak tampak "kosong".
            lastError = "File biner, tidak bisa dibuka sebagai teks: \(item.name)"
        }
    }

    /// Simpan satu tab (dipakai Cmd+S, tap dot dirty, auto-save, close tab).
    func saveTab(_ tab: EditorTab) {
        // v0.3.1: tab gambar tidak pernah disimpan sebagai teks — content-nya
        // kosong, menimpanya akan menghapus file gambar.
        guard !tab.isImage else { return }
        guard var current = openTabs.first(where: { $0.id == tab.id }) else { return }
        do {
            // Menulis langsung ke file asli di folder yang dibuka
            // (Documents atau folder eksternal) — bukan copy.
            try current.content.write(to: current.file.url, atomically: true, encoding: .utf8)
            current.isDirty = false
            if let idx = openTabs.firstIndex(where: { $0.id == tab.id }) {
                openTabs[idx] = current
            }
        } catch {
            lastError = "Gagal menyimpan \(current.file.name): \(error.localizedDescription)"
        }
    }

    func saveActiveTab() {
        guard let tab = activeTab else { return }
        saveTab(tab)
    }

    /// Cmd+S handler — called from ContentView keyboard shortcut.
    func saveActiveTabCommand() { saveActiveTab() }

    /// AI Diff (v0.4): terapkan hasil AI ke tab aktif — ganti SELURUH isi
    /// tab dengan konten baru, tandai dirty, picu auto-save (kalau ON).
    /// Tab gambar ditolak (tidak punya konten teks). Revert dilakukan
    /// dengan TIDAK memanggil ini — tutup DiffView tanpa Accept.
    func applyDiffResult(newContent: String) {
        guard var tab = activeTab, !tab.isImage else { return }
        guard tab.content != newContent else { return }
        tab.content = newContent
        tab.isDirty = true
        activeTab = tab
        scheduleAutoSave(for: tab.id)
    }

    /// Auto-save (v0.3): jadwalkan save 1 detik setelah ketikan terakhir.
    /// Ketikan baru membatalkan jadwal lama — file hanya tersimpan saat
    /// pengguna berhenti mengetik. Tidak jalan kalau auto-save dimatikan.
    func scheduleAutoSave(for tabID: UUID) {
        autoSaveWorkItem?.cancel()
        guard autoSaveEnabled else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.saveTabByID(tabID)
        }
        autoSaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    private func saveTabByID(_ id: UUID) {
        guard let tab = openTabs.first(where: { $0.id == id }), tab.isDirty else { return }
        saveTab(tab)
    }

    func updateActiveTabContent(_ text: String) {
        guard var tab = activeTab, !tab.isImage else { return }
        if tab.content != text {
            tab.content = text
            tab.isDirty = true
            activeTab = tab
            scheduleAutoSave(for: tab.id)
        }
    }

    /// Buka file lalu lompat ke baris tertentu (dipakai Code Search v0.3).
    /// Baris disimpan di pendingJumpLine, dikonsumsi MonacoWebView sekali.
    func openFileAtLine(_ item: FileItem, line: Int) {
        openFile(item)
        guard !item.isImage else { return }
        pendingJumpLine = max(1, line)
        if var tab = activeTab {
            tab.cursorLine = max(1, line)
            tab.cursorColumn = 1
            activeTab = tab
        }
    }

    /// Muat ulang konten tab dari disk (dipakai setelah Replace di Search).
    /// Tab jadi bersih (tidak dirty) karena isinya sama dengan file di disk.
    func reloadTabContent(for url: URL) {
        guard var tab = openTabs.first(where: { $0.file.url == url }), !tab.isImage else { return }
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        tab.content = content
        tab.isDirty = false
        if let idx = openTabs.firstIndex(where: { $0.id == tab.id }) {
            openTabs[idx] = tab
        }
    }

    func closeTab(_ tab: EditorTab) {
        // Jangan buang ketikan: simpan dulu (best-effort) sebelum menutup.
        // Kalau auto-save sudah jalan, tab biasanya sudah bersih di sini.
        if tab.isDirty { saveTab(tab) }
        autoSaveWorkItem?.cancel()
        openTabs.removeAll { $0.id == tab.id }
        if activeTabID == tab.id { activeTabID = openTabs.last?.id }
    }

    // MARK: - Create / delete
    // Semua operasi di bawah ini memakai rootURL aktif — jadi jalan di
    // folder eksternal yang sedang dibuka, bukan hardcode Documents.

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
            // Tutup juga tab file di dalam folder yang dihapus.
            let deletedPath = item.url.standardizedFileURL.path
            openTabs.removeAll {
                $0.file.url == item.url
                || $0.file.url.standardizedFileURL.path.hasPrefix(deletedPath + "/")
            }
            if activeTabID == nil || !openTabs.contains(where: { $0.id == activeTabID }) {
                activeTabID = openTabs.last?.id
            }
            refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Samples (first launch only, Documents saja)

    private func seedSampleFilesIfNeeded() {
        let fm = FileManager.default
        let marker = rootURL.appendingPathComponent("README.md")
        guard !fm.fileExists(atPath: marker.path) else { return }
        let samples: [(String, String)] = [
            ("README.md", """
            # CodePad — Sample Project

            Selamat datang di CodePad v0.3.1 — clone tampilan VS Code untuk iPad.

            - Explorer di kiri, editor Monaco di tengah, AI Agent di kanan.
            - Buka `main.swift` atau `app.js`, edit — Auto-save ON (1 detik
              setelah berhenti mengetik), atau Cmd+S / tap dot di tab.
            - **Open Folder…** di header Explorer untuk membuka folder proyek
              dari Files (iCloud, On My iPad, Working Copy, USB).
            - **Code Search** di Activity Bar (ikon kaca pembesar): cari +
              replace lintas file, lengkap dengan Aa / whole word / regex.
            - Atur 9router di panel AI (ikon sparkles) atau Settings (Cmd+,).
            - Terminal masih Coming Soon — butuh server/laptop.
            """),
            ("main.swift", """
            import Foundation

            // CodePad v0.2 — sample Swift file
            // Edit di Monaco, Cmd+S untuk menyimpan ke folder yang dibuka.

            func greet(name: String) -> String {
                return "Halo, \\(name)! Selamat ngoding di iPad."
            }

            print(greet(name: "Yoga"))
            """),
            ("app.js", """
            // CodePad v0.2 — sample JavaScript file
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
