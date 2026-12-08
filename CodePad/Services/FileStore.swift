import Foundation
import Combine

/// Satu entri folder di daftar Recent (B8). Hanya simpan nama + path
/// string — BUKAN bookmark security-scoped (hanya bookmark folder
/// terakhir yang disimpan, di `bookmarkKey`).
struct RecentFolder: Identifiable, Codable, Hashable {
    var id: String { path }
    let name: String
    let path: String
}

/// Satu entri file di daftar Recent (v1.8, Ctrl+R). Sama seperti
/// RecentFolder: hanya nama + path string (bukan bookmark).
struct RecentFile: Identifiable, Codable, Hashable {
    var id: String { path }
    let name: String
    let path: String
}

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
    /// Live Server (v1.1): kapan + file apa yang terakhir tersimpan.
    /// LivePreviewView mengamati ini untuk reload otomatis saat file
    /// HTML / css / js disimpan (auto-save, Cmd+S, tap dot, Apply AI).
    @Published var lastSavedAt: Date?
    @Published var lastSavedURL: URL?
    /// Auto-save (v0.3): ON default. Ketikan berhenti 1 detik → tab
    /// aktif tersimpan otomatis, dot dirty hilang. Bisa dimatikan di Settings.
    @Published var autoSaveEnabled: Bool {
        didSet { UserDefaults.standard.set(autoSaveEnabled, forKey: Self.autoSaveKey) }
    }
    private static let autoSaveKey = "codepad.autoSave"
    private var autoSaveWorkItem: DispatchWorkItem?
    /// Format on Save (v1.5): jadwal tulis yang ditunda ~0,7 detik
    /// supaya format sempat jalan dulu. Dibatalkan kalau save baru datang.
    private var formatSaveWorkItem: DispatchWorkItem?
    /// Root aktif — bisa Documents (sandbox) atau folder eksternal.
    @Published var rootURL: URL
    /// Nama folder aktif, ditampilkan di header Explorer.
    @Published var rootName: String = "Documents"
    /// true kalau root saat ini folder eksternal (bukan Documents).
    @Published var isExternalFolder: Bool = false

    /// Folder eksternal yang sedang diakses (security-scoped). Nil kalau
    /// root = Documents. Harus di-stop sebelum diganti / ditutup.
    private var scopedFolderURL: URL?
    /// File single (di luar root, dari Open File… B6) yang sedang diakses
    /// security-scoped. Akses dilepas saat tab-nya ditutup.
    private var scopedSingleFileURLs: Set<URL> = []

    /// Folder terakhir yang dibuka (B8) — max 5, terbaru di depan.
    @Published var recentFolders: [RecentFolder] = []
    /// File terakhir yang dibuka (v1.8, Ctrl+R) — max 10, terbaru
    /// di depan. Dicatat di openFile (teks, gambar, video).
    @Published var recentFiles: [RecentFile] = []

    /// Satu snapshot isi file (v1.4, File History). Dibuat SEBELUM Diff
    /// Accept / Apply AI, supaya perubahan AI selalu bisa dikembalikan.
    struct FileSnapshot: Identifiable {
        let id = UUID()
        /// File yang di-snapshot (URL saat snapshot dibuat).
        let fileURL: URL
        let fileName: String
        let content: String
        let date: Date
        /// "Diff Accept" / "Apply AI" / "Sebelum pulihkan".
        let source: String
    }

    /// Riwayat snapshot — DI MEMORI SAJA (hilang saat app ditutup,
    /// dicatat jujur di README). Maks 10 per file, maks 100KB per
    /// snapshot (lebih besar di-skip diam-diam).
    @Published var historySnapshots: [FileSnapshot] = []
    private static let maxSnapshotsPerFile = 10
    private static let maxSnapshotBytes = 100_000

    /// Cabang git folder aktif (v1.4) — dibaca dari .git/HEAD saat
    /// refresh(); kalau tidak ada .git → "main" (tampilan lama).
    @Published var gitBranch: String = "main"

    private static let bookmarkKey = "codepad.folderBookmark"
    private static let recentFoldersKey = "codepad.recentFolders"
    private static let recentFilesKey = "codepad.recentFiles"
    private static let openTabsKey = "codepad.openTabs"
    private static let maxRecentFolders = 5
    private static let maxRecentFiles = 10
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
        loadRecentFolders()
        loadRecentFiles()
        // Coba pulihkan folder yang terakhir dibuka (bookmark).
        // Kalau gagal / tidak ada bookmark → fallback ke Documents.
        if !restoreOpenedFolder() {
            self.rootURL = Self.documentsURL
            self.rootName = "Documents"
            self.isExternalFolder = false
            seedSampleFilesIfNeeded()
        }
        refresh()
        // B9: buka lagi tab yang terbuka saat app terakhir ditutup.
        restoreOpenTabs()
    }

    deinit {
        autoSaveWorkItem?.cancel()
        scopedFolderURL?.stopAccessingSecurityScopedResource()
        for url in scopedSingleFileURLs {
            url.stopAccessingSecurityScopedResource()
        }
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
        // B8: catat ke Recent. B9: tab lama sudah ditutup di atas, jadi
        // persist di sini menyimpan daftar kosong (tab folder lama tidak
        // boleh kembali saat restart).
        recordRecentFolder(url: url)
        persistOpenTabs()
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
            // B8: folder hasil restore tetap masuk daftar Recent.
            recordRecentFolder(url: url)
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
        // B9: semua tab sudah ditutup di atas → persist daftar kosong.
        persistOpenTabs()
    }

    private func stopScopedAccess() {
        scopedFolderURL?.stopAccessingSecurityScopedResource()
        scopedFolderURL = nil
    }

    private func isSameURL(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.path == b.standardizedFileURL.path
    }

    private func closeAllTabs() {
        // Lepas akses security-scoped file single (B6) yang tab-nya ikut
        // tertutup — jangan biarkan akses menggantung tanpa tab.
        for url in scopedSingleFileURLs {
            url.stopAccessingSecurityScopedResource()
        }
        scopedSingleFileURLs.removeAll()
        openTabs.removeAll()
        activeTabID = nil
    }

    private func saveAllDirtyTabs() {
        for var tab in openTabs where tab.isDirty && !tab.isImage && !tab.isVideo {
            // writeTabContent menangani fallback copy untuk tab single-file
            // yang aksesnya sudah habis (B6).
            if writeTabContent(tab) {
                tab.isDirty = false
                if let idx = openTabs.firstIndex(where: { $0.id == tab.id }) {
                    openTabs[idx] = tab
                }
            }
        }
    }

    /// Tulis isi tab ke file aslinya. Return true kalau berhasil.
    /// Tab single-file (B6, di luar root): kalau write gagal karena akses
    /// security-scoped sudah habis, simpan copy ke rootURL dengan nama yang
    /// sama supaya ketikan tidak hilang, dan jelaskan lewat lastError.
    @discardableResult
    private func writeTabContent(_ tab: EditorTab) -> Bool {
        do {
            try tab.content.write(to: tab.file.url, atomically: true, encoding: .utf8)
            // v1.1: beri tahu Live Preview bahwa file ini baru disimpan.
            lastSavedURL = tab.file.url
            lastSavedAt = Date()
            return true
        } catch {
            if scopedSingleFileURLs.contains(tab.file.url) {
                let fallback = rootURL.appendingPathComponent(tab.file.name)
                if !FileManager.default.fileExists(atPath: fallback.path) {
                    do {
                        try tab.content.write(to: fallback, atomically: true, encoding: .utf8)
                        lastError = "Akses ke \(tab.file.name) sudah habis — disimpan sebagai copy di \(rootName)."
                        refresh()
                        return true
                    } catch {
                        // Jatuh ke lastError umum di bawah.
                    }
                } else {
                    lastError = "Gagal menyimpan \(tab.file.name) (akses habis) dan copy \(tab.file.name) sudah ada di \(rootName)."
                    return false
                }
            }
            lastError = "Gagal menyimpan \(tab.file.name): \(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Tree

    func refresh() {
        rootItems = loadChildren(of: rootURL, depth: 0)
        refreshGitBranch()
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
            recordRecentFile(url: item.url)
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
                recordRecentFile(url: item.url)
            } else {
                lastError = "Tidak bisa membaca gambar \(item.name) (file kosong / belum ter-download dari iCloud)."
            }
            return
        }
        // v1.8: video (MP4/MOV/M4V) dibuka sebagai preview AVPlayer,
        // BUKAN dipaksa jadi teks — sama seperti gambar di atas.
        if item.isVideo {
            let size = (try? FileManager.default.attributesOfItem(atPath: item.url.path)[.size] as? Int64) ?? 0
            if size > 0 {
                var tab = EditorTab(file: item, content: "")
                tab.isVideo = true
                tab.fileSize = size
                openTabs.append(tab)
                activeTabID = tab.id
                recordRecentFile(url: item.url)
            } else {
                lastError = "Tidak bisa membaca video \(item.name) (file kosong / belum ter-download dari iCloud)."
            }
            return
        }
        do {
            let content = try String(contentsOf: item.url, encoding: .utf8)
            let tab = EditorTab(file: item, content: content)
            openTabs.append(tab)
            activeTabID = tab.id
            recordRecentFile(url: item.url)
            persistOpenTabs()
        } catch {
            // Fallback: teks non-UTF-8 (mis. Latin-1) tanpa byte NUL.
            if let data = try? Data(contentsOf: item.url),
               !data.prefix(8192).contains(0),
               let content = String(data: data, encoding: .isoLatin1) {
                let tab = EditorTab(file: item, content: content)
                openTabs.append(tab)
                activeTabID = tab.id
                recordRecentFile(url: item.url)
                persistOpenTabs()
                return
            }
            // File biner / belum ter-download dari iCloud / permission:
            // v0.3.1 JANGAN buka tab kosong diam-diam — beri error jelas
            // dan jangan buat tab, supaya editor tidak tampak "kosong".
            lastError = "File biner, tidak bisa dibuka sebagai teks: \(item.name)"
        }
    }

    /// Simpan satu tab (dipakai Cmd+S, tap dot dirty, auto-save, close tab).
    /// Format on Save (v1.5): kalau toggle ON dan tab ini adalah tab AKTIF
    /// (satu-satunya yang punya Monaco untuk diformat), tulis ditunda
    /// ~0,7 detik dan EditorView diminta format dulu (notifikasi
    /// .formatBeforeSave). Hasil format mengalir lewat contentChanged →
    /// tab ter-update → save tertunda menulis isi yang sudah diformat.
    /// Kalau bahasa tidak punya formatter, format mengembalikan
    /// "no-formatter" dan save tetap jalan normal — tidak pernah diblokir.
    /// allowFormatDelay = false untuk closeTab: tab ditutup SEKARANG, jadi
    /// tulis tertunda akan kehilangan tab-nya (saveTabByID tidak menemukan
    /// id) dan ketikan hilang — close selalu menulis langsung.
    func saveTab(_ tab: EditorTab, allowFormatDelay: Bool = true) {
        // v0.3.1: tab gambar tidak pernah disimpan sebagai teks — content-nya
        // kosong, menimpanya akan menghapus file gambar. v1.8: sama
        // untuk tab video (content kosong, file video tidak boleh tertimpa).
        guard !tab.isImage && !tab.isVideo else { return }
        guard openTabs.contains(where: { $0.id == tab.id }) else { return }
        if allowFormatDelay && EditorSettings.shared.formatOnSave && tab.id == activeTabID {
            NotificationCenter.default.post(name: .formatBeforeSave, object: nil)
            formatSaveWorkItem?.cancel()
            // PENTING: tulis tertunda memanggil writeTabNow (tulis langsung),
            // BUKAN saveTabByID → saveTab — itu akan masuk jalur tunda lagi
            // dan save tidak pernah terjadi (loop format tiap 0,7 detik).
            let item = DispatchWorkItem { [weak self] in self?.writeTabNow(tab.id) }
            formatSaveWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: item)
            return
        }
        guard var current = openTabs.first(where: { $0.id == tab.id }) else { return }
        // Menulis langsung ke file asli di folder yang dibuka
        // (Documents atau folder eksternal) — bukan copy. writeTabContent
        // menangani fallback copy untuk tab single-file (B6).
        if writeTabContent(current) {
            current.isDirty = false
            if let idx = openTabs.firstIndex(where: { $0.id == tab.id }) {
                openTabs[idx] = current
            }
        }
    }

    func saveActiveTab() {
        guard let tab = activeTab else { return }
        saveTab(tab)
    }

    /// Cmd+S handler — called from ContentView keyboard shortcut.
    func saveActiveTabCommand() { saveActiveTab() }

    /// Save All (v1.8, Cmd+Shift+S): simpan SEMUA tab teks yang dirty.
    /// Tulis langsung (tanpa tunda format) — jalur tunda format hanya
    /// untuk tab aktif; tab lain tidak punya Monaco untuk diformat.
    /// Tab gambar/video dilewati (saveTab menolaknya).
    func saveAllTabs() {
        for tab in openTabs where tab.isDirty {
            saveTab(tab, allowFormatDelay: false)
        }
    }

    /// AI Diff (v0.4): terapkan hasil AI ke tab aktif — ganti SELURUH isi
    /// tab dengan konten baru, tandai dirty, picu auto-save (kalau ON).
    /// Tab gambar ditolak (tidak punya konten teks). Revert dilakukan
    /// dengan TIDAK memanggil ini — tutup DiffView tanpa Accept.
    /// v1.4: snapshot dulu, supaya Accept bisa di-undo lewat Riwayat.
    func applyDiffResult(newContent: String) {
        _ = applyAIContent(newContent, source: "Diff Accept")
    }

    /// Terapkan isi baru dari AI ke tab aktif (v1.7, auto-apply +
    /// Diff Accept manual — satu jalur). Snapshot dibuat dulu dengan
    /// `source` yang diberikan. Return nomor baris baru yang ditambah
    /// AI + jumlah baris yang dihapus, untuk decoration hijau inline
    /// dan banner Urungkan; nil kalau tidak ada yang diterapkan
    /// (tidak ada tab / tab gambar / isi sama persis).
    /// PENTING: pemanggil (AIAgentPanel) harus sudah memverifikasi
    /// tab yang dituju masih tab yang sama seperti saat AI dikirim —
    /// fungsi ini hanya menerapkan ke tab AKTIF saat dipanggil.
    @discardableResult
    func applyAIContent(_ newContent: String, source: String) -> (addedLines: [Int], addedCount: Int, removedCount: Int)? {
        guard var tab = activeTab, !tab.isImage else { return nil }
        guard tab.content != newContent else { return nil }
        let result = DiffService.diff(old: tab.content, new: newContent)
        let addedLines = result.lines.compactMap { line -> Int? in
            guard line.kind == .added else { return nil }
            return line.newLineNumber
        }
        snapshotActiveTab(source: source)
        tab.content = newContent
        tab.isDirty = true
        activeTab = tab
        scheduleAutoSave(for: tab.id)
        return (addedLines, result.addedCount, result.removedCount)
    }

    /// Snapshot terbaru untuk satu file (v1.7) — dipakai tombol
    /// "Urungkan" di banner auto-apply: snapshot ini adalah isi file
    /// SEBELUM apply terakhir (dibuat applyAIContent di atas).
    func latestSnapshot(for url: URL) -> FileSnapshot? {
        historySnapshots.last { $0.fileURL == url }
    }

    // MARK: - File History (v1.4)

    /// Simpan snapshot isi tab aktif (sebelum perubahan AI). Dipanggil
    /// dari applyDiffResult ("Diff Accept") dan dari handler Apply AI di
    /// ContentView ("Apply AI"). Snapshot >100KB di-skip diam-diam;
    /// per file hanya 10 snapshot terbaru yang disimpan.
    func snapshotActiveTab(source: String) {
        guard let tab = activeTab, !tab.isImage else { return }
        guard tab.content.utf8.count <= Self.maxSnapshotBytes else { return }
        historySnapshots.append(FileSnapshot(
            fileURL: tab.file.url, fileName: tab.file.name,
            content: tab.content, date: Date(), source: source))
        // Potong per file ke 10 terbaru (yang lama dibuang).
        var kept: [FileSnapshot] = []
        var counts: [URL: Int] = [:]
        for snap in historySnapshots.reversed() {
            let n = counts[snap.fileURL, default: 0]
            guard n < Self.maxSnapshotsPerFile else { continue }
            counts[snap.fileURL] = n + 1
            kept.append(snap)
        }
        historySnapshots = kept.reversed()
    }

    /// Snapshot untuk file aktif, terbaru di depan.
    func snapshots(for url: URL) -> [FileSnapshot] {
        historySnapshots.filter { $0.fileURL == url }.reversed()
    }

    /// Pulihkan isi file dari snapshot. Snapshot saat ini disimpan dulu
    /// ("Sebelum pulihkan") supaya restore tidak menghilangkan apa pun.
    /// Tab ditandai dirty, auto-save jalan seperti biasa.
    func restoreSnapshot(_ snap: FileSnapshot) {
        // Buka dulu tab file itu kalau belum terbuka.
        if !openTabs.contains(where: { $0.file.url == snap.fileURL }) {
            let item = FileItem(url: snap.fileURL, name: snap.fileName,
                                isDirectory: false, children: nil)
            guard !item.isImage else { return }
            openFile(item)
        }
        guard var tab = openTabs.first(where: { $0.file.url == snap.fileURL }),
              !tab.isImage else { return }
        activeTabID = tab.id
        // Snapshot kondisi saat ini dulu (kalau isinya beda).
        if tab.content != snap.content {
            snapshotActiveTab(source: "Sebelum pulihkan")
            tab.content = snap.content
            tab.isDirty = true
            activeTab = tab
            scheduleAutoSave(for: tab.id)
        }
    }

    // MARK: - Git branch (v1.4)

    /// Baca cabang dari .git/HEAD di root aktif: "ref: refs/heads/<nama>"
    /// → nama cabang; HEAD ada tapi bukan ref (detached) → "detached";
    /// tidak ada .git → "main" (tampilan lama). Dipanggil dari refresh().
    func refreshGitBranch() {
        let headURL = rootURL.appendingPathComponent(".git/HEAD")
        guard let raw = try? String(contentsOf: headURL, encoding: .utf8) else {
            gitBranch = "main"
            return
        }
        let head = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("ref: refs/heads/") {
            let name = String(head.dropFirst("ref: refs/heads/".count))
            gitBranch = name.isEmpty ? "main" : name
        } else if !head.isEmpty {
            gitBranch = "detached"
        } else {
            gitBranch = "main"
        }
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

    /// Tulis tab ke disk TANPA jalur Format on Save (dipakai tulis
    /// tertunda v1.5 — lihat saveTab). Menulis isi tab saat ini.
    private func writeTabNow(_ id: UUID) {
        guard var tab = openTabs.first(where: { $0.id == id }),
              tab.isDirty, !tab.isImage else { return }
        if writeTabContent(tab) {
            tab.isDirty = false
            if let idx = openTabs.firstIndex(where: { $0.id == id }) {
                openTabs[idx] = tab
            }
        }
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

    /// Update isi tab NON-AKTIF berdasarkan id (v1.5, Split Editor:
    /// kolom kanan mengetik di tab yang bukan tab aktif). Sama seperti
    /// updateActiveTabContent, tapi tidak menyentuh activeTabID.
    func updateTabContent(id: UUID, text: String) {
        guard var tab = openTabs.first(where: { $0.id == id }), !tab.isImage else { return }
        guard tab.content != text else { return }
        tab.content = text
        tab.isDirty = true
        if let idx = openTabs.firstIndex(where: { $0.id == id }) {
            openTabs[idx] = tab
        }
        scheduleAutoSave(for: id)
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
        // v1.5: tulis LANGSUNG (allowFormatDelay: false) — tulis tertunda
        // akan kehilangan tab-nya karena tab dihapus di bawah ini.
        if tab.isDirty { saveTab(tab, allowFormatDelay: false) }
        autoSaveWorkItem?.cancel()
        openTabs.removeAll { $0.id == tab.id }
        // v1.6 (bug LuminaCode — "udah ku close semua kok masih kebuka
        // kode"): saat tab TERAKHIR ditutup, activeTabID HARUS nil, bukan
        // menunjuk tab yang sudah tidak ada. openTabs.last?.id sudah
        // nil kalau list kosong — EditorView/Outline/StatusBar semuanya
        // membaca activeTab, jadi editor bersih + Welcome page tampil.
        // Sudah diverifikasi dengan membaca alur ini: tidak ada tempat
        // lain yang menyimpan tab aktif (MonacoWebView di-key .id(tab.id)
        // dan ikut terhapus saat activeTab nil).
        if activeTabID == tab.id { activeTabID = openTabs.last?.id }
        // B6: lepas akses security-scoped file single yang tab-nya ditutup.
        releaseSingleFileAccess(for: tab.file.url)
        persistOpenTabs()
    }

    /// Tutup tab AKTIF (v1.6, Cmd+W / Command Palette "Close Tab").
    /// Perilaku dirty SAMA seperti tombol X di tab: tab disimpan dulu
    /// (best-effort, tanpa dialog) — tidak ada ketikan yang dibuang
    /// diam-diam, baik auto-save ON maupun OFF. Kalau tidak ada tab
    /// aktif, tidak ngapa-ngapain.
    func closeActiveTab() {
        guard let tab = activeTab else { return }
        closeTab(tab)
    }

    /// Buat file baru "Untitled.swift" (naik ke Untitled-1.swift dst
    /// kalau sudah ada) di folder aktif, lalu buka di tab baru (v1.6 —
    /// dipakai tombol "New File" di Welcome page; logika yang sama
    /// sebelumnya hidup di CommandPalette.createUntitledFile).
    @discardableResult
    func createUntitledFile() -> Bool {
        var name = "Untitled.swift"
        var n = 0
        while FileManager.default.fileExists(atPath: rootURL.appendingPathComponent(name).path) {
            n += 1
            name = "Untitled-\(n).swift"
        }
        guard createFile(named: name) else { return false }
        let url = rootURL.appendingPathComponent(name)
        guard let item = rootItems.first(where: { $0.url == url }) else { return false }
        openFile(item)
        return true
    }

    // MARK: - Create / delete
    // Semua operasi di bawah ini memakai rootURL aktif — jadi jalan di
    // folder eksternal yang sedang dibuka, bukan hardcode Documents.

    @discardableResult
    func createFile(named name: String, in folder: URL? = nil, content: String = "") -> Bool {
        let dir = folder ?? rootURL
        let url = dir.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            lastError = "File \(name) sudah ada."; return false
        }
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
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

    // MARK: - Open File (satu file, B6)

    /// Buka SATU file dari UIDocumentPicker (bisa di luar root).
    /// Akses security-scoped dipertahankan di `scopedSingleFileURLs`
    /// selama tab-nya terbuka; dilepas saat tab ditutup (closeTab).
    /// Gambar/biner ditolak dengan lastError yang jelas (logika baca
    /// sama seperti openFile: UTF-8, fallback Latin-1 tanpa byte NUL).
    func openSingleFile(url: URL) {
        if let existing = openTabs.first(where: { $0.file.url == url }) {
            activeTabID = existing.id
            return
        }
        let fm = FileManager.default
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey]),
              values.isDirectory == false,
              fm.fileExists(atPath: url.path) else {
            lastError = "File tidak bisa dibuka: \(url.lastPathComponent)"
            return
        }
        let item = FileItem(url: url, name: url.lastPathComponent,
                            isDirectory: false, children: nil)
        guard !item.isImage else {
            lastError = "Gambar tidak bisa dibuka lewat Open File (hanya file teks): \(item.name)"
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        if scoped { scopedSingleFileURLs.insert(url) }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let tab = EditorTab(file: item, content: content)
            openTabs.append(tab)
            activeTabID = tab.id
        } catch {
            if let data = try? Data(contentsOf: url),
               !data.prefix(8192).contains(0),
               let content = String(data: data, encoding: .isoLatin1) {
                let tab = EditorTab(file: item, content: content)
                openTabs.append(tab)
                activeTabID = tab.id
                return
            }
            // Gagal dibuka: jangan biarkan akses menggantung.
            if scoped {
                scopedSingleFileURLs.remove(url)
                url.stopAccessingSecurityScopedResource()
            }
            lastError = "File biner, tidak bisa dibuka sebagai teks: \(item.name)"
        }
    }

    /// Lepas akses security-scoped satu file single (B6). Tidak stop kalau
    /// masih ada tab lain yang memakai URL yang sama.
    private func releaseSingleFileAccess(for url: URL) {
        guard !openTabs.contains(where: { $0.file.url == url }) else { return }
        if scopedSingleFileURLs.contains(url) {
            scopedSingleFileURLs.remove(url)
            url.stopAccessingSecurityScopedResource()
        }
    }

    // MARK: - Rename / Duplicate (B5)

    /// Rename file/folder. Tab yang terbuka dan menunjuk file lama (atau
    /// file di dalam folder lama) ikut pindah ke URL baru — isi dan
    /// status dirty dipertahankan. Nama tujuan yang sudah ada ditolak
    /// lewat lastError, tidak crash.
    func renameItem(_ item: FileItem, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.name else { return }
        guard !trimmed.contains("/") else {
            lastError = "Nama tidak boleh mengandung \"/\"."; return
        }
        let newURL = item.url.deletingLastPathComponent().appendingPathComponent(trimmed)
        guard !FileManager.default.fileExists(atPath: newURL.path) else {
            lastError = "Sudah ada file bernama \(trimmed)."; return
        }
        do {
            try FileManager.default.moveItem(at: item.url, to: newURL)
            // Pindahkan tab yang menunjuk file lama / isi folder lama.
            let oldPath = item.url.standardizedFileURL.path
            let newPath = newURL.standardizedFileURL.path
            for idx in openTabs.indices {
                let tabPath = openTabs[idx].file.url.standardizedFileURL.path
                guard tabPath == oldPath || tabPath.hasPrefix(oldPath + "/") else { continue }
                let suffix = String(tabPath.dropFirst(oldPath.count))
                let updatedURL = URL(fileURLWithPath: newPath + suffix)
                let old = openTabs[idx]
                let newItem = FileItem(url: updatedURL, name: updatedURL.lastPathComponent,
                                       isDirectory: old.file.isDirectory,
                                       children: old.file.children)
                // EditorTab tidak punya init(id:) — memberwise init
                // Swift tidak menerima argumen id di sini (build v1.0
                // gagal "extra argument 'id'"). Buat tab baru (id baru)
                // dan pindahkan activeTabID kalau tab lama sedang aktif.
                let wasActive = activeTabID == old.id
                let newTab = EditorTab(file: newItem, content: old.content,
                                       isImage: old.isImage, isVideo: old.isVideo,
                                       fileSize: old.fileSize,
                                       isDirty: old.isDirty,
                                       cursorLine: old.cursorLine,
                                       cursorColumn: old.cursorColumn)
                openTabs[idx] = newTab
                if wasActive { activeTabID = newTab.id }
                // Tab single-file ikut pindah URL aksesnya (best-effort;
                // kalau write ke path baru gagal, saveTab pakai fallback).
                if scopedSingleFileURLs.contains(old.file.url) {
                    scopedSingleFileURLs.remove(old.file.url)
                    scopedSingleFileURLs.insert(updatedURL)
                }
            }
            refresh()
            persistOpenTabs()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Duplikasi file/folder ke "<nama> copy.<ext>" ("copy 2", "copy 3",
    /// … kalau sudah ada). Folder di-copy rekursif oleh FileManager.
    func duplicateItem(_ item: FileItem) {
        let fm = FileManager.default
        let parent = item.url.deletingLastPathComponent()
        let base = item.url.deletingPathExtension().lastPathComponent
        let ext = item.url.pathExtension
        var n = 1
        var candidate: String
        repeat {
            candidate = n == 1
                ? (ext.isEmpty ? "\(base) copy" : "\(base) copy.\(ext)")
                : (ext.isEmpty ? "\(base) copy \(n)" : "\(base) copy \(n).\(ext)")
            n += 1
        } while fm.fileExists(atPath: parent.appendingPathComponent(candidate).path)
        do {
            try fm.copyItem(at: item.url, to: parent.appendingPathComponent(candidate))
            refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Open Recent (B8)

    private func loadRecentFolders() {
        guard let data = UserDefaults.standard.data(forKey: Self.recentFoldersKey),
              let decoded = try? JSONDecoder().decode([RecentFolder].self, from: data) else { return }
        recentFolders = decoded
    }

    /// File terakhir yang dibuka (v1.8, Ctrl+R) — muat dari UserDefaults.
    private func loadRecentFiles() {
        guard let data = UserDefaults.standard.data(forKey: Self.recentFilesKey),
              let decoded = try? JSONDecoder().decode([RecentFile].self, from: data) else { return }
        recentFiles = decoded
    }

    /// Catat file ke Recent: terbaru di depan, dedup per path, max 10.
    /// Dipanggil openFile (teks, gambar, video) — termasuk saat file
    /// yang sudah terbuka diaktifkan lagi.
    private func recordRecentFile(url: URL) {
        let path = url.standardizedFileURL.path
        let name = url.lastPathComponent
        recentFiles.removeAll { $0.path == path }
        recentFiles.insert(RecentFile(name: name, path: path), at: 0)
        if recentFiles.count > Self.maxRecentFiles {
            recentFiles = Array(recentFiles.prefix(Self.maxRecentFiles))
        }
        if let data = try? JSONEncoder().encode(recentFiles) {
            UserDefaults.standard.set(data, forKey: Self.recentFilesKey)
        }
    }

    /// Hapus daftar Recent (file + folder) — dipakai tombol "Bersihkan"
    /// di sheet Recent. UserDefaults ikut dihapus supaya tidak muncul lagi.
    func clearRecent() {
        recentFiles = []
        recentFolders = []
        UserDefaults.standard.removeObject(forKey: Self.recentFilesKey)
        UserDefaults.standard.removeObject(forKey: Self.recentFoldersKey)
    }

    /// Catat folder ke Recent: terbaru di depan, dedup per path, max 5.
    private func recordRecentFolder(url: URL) {
        let path = url.standardizedFileURL.path
        let name = url.lastPathComponent.isEmpty ? "Documents" : url.lastPathComponent
        recentFolders.removeAll { $0.path == path }
        recentFolders.insert(RecentFolder(name: name, path: path), at: 0)
        if recentFolders.count > Self.maxRecentFolders {
            recentFolders = Array(recentFolders.prefix(Self.maxRecentFolders))
        }
        if let data = try? JSONEncoder().encode(recentFolders) {
            UserDefaults.standard.set(data, forKey: Self.recentFoldersKey)
        }
    }

    /// Buka lagi folder dari daftar Recent. Return true kalau berhasil.
    /// Kalau gagal (bookmark tidak valid / izin habis), set lastError dan
    /// return false — pemanggil membuka DocumentPicker. Tidak pernah crash.
    /// Tidak menyimpan bookmark per recent — hanya bookmark terakhir
    /// (folder yang sedang aktif) yang dipakai.
    @discardableResult
    func openRecentFolder(_ recent: RecentFolder) -> Bool {
        let url = URL(fileURLWithPath: recent.path)
        let fm = FileManager.default
        // 1) Documents — selalu bisa dibuka, tanpa scoped access.
        if isSameURL(url, Self.documentsURL) {
            closeFolder()
            return true
        }
        // 2) Sudah jadi root aktif.
        if isSameURL(url, rootURL) { return true }
        // 3) Folder yang bookmark-nya masih tersimpan, atau subfoldernya:
        //    resolve bookmark, lalu turunkan path relatif dari bookmark
        //    supaya URL hasil turunan tetap security-scoped.
        if let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) {
            var isStale = false
            if let bookmarkURL = try? URL(resolvingBookmarkData: data, options: [],
                                          relativeTo: nil, bookmarkDataIsStale: &isStale) {
                let bookmarkPath = bookmarkURL.standardizedFileURL.path
                let recentPath = url.standardizedFileURL.path
                if recentPath == bookmarkPath || recentPath.hasPrefix(bookmarkPath + "/") {
                    let relative = String(recentPath.dropFirst(bookmarkPath.count))
                        .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    var target = bookmarkURL
                    if !relative.isEmpty {
                        for part in relative.split(separator: "/") {
                            target.appendPathComponent(String(part))
                        }
                    }
                    if fm.fileExists(atPath: target.path) {
                        openFolder(url: target)
                        return true
                    }
                }
            }
        }
        // 4) Folder sandbox lain (mis. subfolder Documents) — coba langsung;
        //    openFolder menangani startAccessing yang gagal untuk folder
        //    sandbox (tetap bisa dipakai tanpa scoped access).
        if url.path.hasPrefix(Self.documentsURL.standardizedFileURL.path + "/"),
           fm.fileExists(atPath: url.path) {
            openFolder(url: url)
            return true
        }
        lastError = "Folder tidak bisa dibuka lagi, pilih ulang lewat Open Folder…"
        return false
    }

    // MARK: - Session restore (B9)

    /// Simpan daftar tab terbuka (path file, hanya tab teks non-gambar yang
    /// URL-nya di bawah rootURL) ke UserDefaults. Dipanggil setiap kali
    /// openFile/closeTab/openFolder/closeFolder — openFolder/closeFolder
    /// memanggilnya SETELAH closeAllTabs supaya daftar yang tersimpan
    /// kosong dan tab folder lama tidak kembali saat restart.
    private func persistOpenTabs() {
        let rootPath = rootURL.standardizedFileURL.path
        let paths = openTabs
            .filter { !$0.isImage && !$0.isVideo && $0.file.url.standardizedFileURL.path.hasPrefix(rootPath + "/") }
            .map { $0.file.url.path }
        UserDefaults.standard.set(paths, forKey: Self.openTabsKey)
    }

    /// Buka kembali tab-tab dari sesi sebelumnya (dipanggil init setelah
    /// refresh()). File yang sudah tidak ada di disk / bukan teks /
    /// di luar root dilewati diam-diam, tanpa lastError.
    private func restoreOpenTabs() {
        guard let paths = UserDefaults.standard.stringArray(forKey: Self.openTabsKey) else { return }
        let rootPath = rootURL.standardizedFileURL.path
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard url.standardizedFileURL.path.hasPrefix(rootPath + "/"),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            let item = FileItem(url: url, name: url.lastPathComponent,
                                isDirectory: false, children: nil)
            // Lewati diam-diam: gambar, video, dan file biner (byte NUL di awal).
            guard !item.isImage && !item.isVideo else { continue }
            if let data = try? Data(contentsOf: url),
               data.prefix(8192).contains(0) { continue }
            openFile(item)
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
            - Terminal (v1.2): panel bawah — Lokal = JS murni, Remote = Node/Python di VPS via codepad-runner.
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
