import Foundation

/// Code Search lintas file (v0.3) — logika murni, tanpa UI.
/// Cari di seluruh folder aktif (rootURL FileStore), rekursif.
/// Batasan: skip folder `.git` / `node_modules` / build, skip file biner,
/// skip file > 1 MB, maks 200 match. Replace menulis langsung ke file.
enum SearchService {

    struct Options {
        var caseSensitive = false
        var wholeWord = false
        var useRegex = false
    }

    struct Match: Identifiable, Hashable {
        let id = UUID()
        let fileURL: URL
        let fileName: String
        let relativePath: String
        let line: Int          // 1-based
        let lineText: String   // isi baris (tanpa \r), dipangkas untuk tampilan
        let column: Int        // offset UTF-16 di dalam baris
        let length: Int        // panjang match (UTF-16)
    }

    struct FileResults: Identifiable {
        let id = UUID()
        let fileURL: URL
        let fileName: String
        let relativePath: String
        var matches: [Match]
    }

    enum SearchError: LocalizedError {
        case emptyQuery
        case invalidRegex(String)
        var errorDescription: String? {
            switch self {
            case .emptyQuery: return "Ketik dulu kata yang dicari."
            case .invalidRegex(let msg): return "Regex tidak valid: \(msg)"
            }
        }
    }

    static let maxMatches = 200
    static let maxFileSize: Int = 1_048_576 // 1 MB
    private static let skippedDirs: Set<String> = [
        ".git", "node_modules", ".build", "DerivedData", ".swiftpm",
        "Pods", ".venv", "__pycache__", ".idea", ".vscode"
    ]

    // MARK: - Search

    /// Cari `query` di semua file teks di bawah `root`.
    /// Berjalan sinkron — panggil dari Task.detached supaya UI tidak freeze.
    static func search(root: URL, query: String, options: Options) throws -> [FileResults] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SearchError.emptyQuery
        }
        let regex = try makeRegex(query: query, options: options)
        let files = listTextFiles(root: root)
        var results: [FileResults] = []
        var total = 0
        for file in files {
            guard total < maxMatches else { break }
            guard let content = readText(file: file) else { continue }
            let relative = relativePath(of: file, root: root)
            var matches: [Match] = []
            let lines = content.components(separatedBy: "\n")
            for (idx, rawLine) in lines.enumerated() {
                let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
                let range = NSRange(line.startIndex..., in: line)
                for m in regex.matches(in: line, options: [], range: range) {
                    guard total < maxMatches else { break }
                    let snippet = line.trimmingCharacters(in: .whitespaces)
                    matches.append(Match(
                        fileURL: file,
                        fileName: file.lastPathComponent,
                        relativePath: relative,
                        line: idx + 1,
                        lineText: String(snippet.prefix(120)),
                        column: m.range.location,
                        length: m.range.length))
                    total += 1
                }
                if total >= maxMatches { break }
            }
            if !matches.isEmpty {
                results.append(FileResults(fileURL: file,
                                           fileName: file.lastPathComponent,
                                           relativePath: relative,
                                           matches: matches))
            }
        }
        return results
    }

    // MARK: - Replace

    /// Ganti satu match saja (baris + kolom dari hasil search).
    /// Return true kalau berhasil ditulis.
    @discardableResult
    static func replace(match: Match, with replacement: String) -> Bool {
        guard let content = readText(file: match.fileURL) else { return false }
        let lines = content.components(separatedBy: "\n")
        guard match.line >= 1, match.line <= lines.count else { return false }
        // Hitung offset UTF-16 awal baris target di dalam seluruh file.
        var offset = 0
        for i in 0..<(match.line - 1) {
            offset += lines[i].utf16.count + 1 // +1 untuk "\n"
        }
        let nsContent = content as NSString
        let range = NSRange(location: offset + match.column, length: match.length)
        guard range.location + range.length <= nsContent.length else { return false }
        let newContent = nsContent.replacingCharacters(in: range, with: replacement)
        do {
            try newContent.write(to: match.fileURL, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Ganti semua match di semua file. Return (file yang berubah, jumlah penggantian).
    /// `replacement` diperlakukan sebagai teks literal (tanda `$` di-escape
    /// supaya tidak dibaca sebagai backreference oleh NSRegularExpression).
    static func replaceAll(root: URL, query: String, replacement: String,
                           options: Options) throws -> (filesChanged: Int, replacements: Int) {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SearchError.emptyQuery
        }
        let regex = try makeRegex(query: query, options: options)
        let template = replacement.replacingOccurrences(of: "$", with: "$$")
        var filesChanged = 0
        var total = 0
        for file in listTextFiles(root: root) {
            guard let content = readText(file: file) else { continue }
            let full = NSRange(content.startIndex..., in: content)
            let count = regex.numberOfMatches(in: content, options: [], range: full)
            guard count > 0 else { continue }
            let newContent = regex.stringByReplacingMatches(
                in: content, options: [], range: full, withTemplate: template)
            do {
                try newContent.write(to: file, atomically: true, encoding: .utf8)
                filesChanged += 1
                total += count
            } catch {
                continue
            }
        }
        return (filesChanged, total)
    }

    // MARK: - Helpers

    private static func makeRegex(query: String, options: Options) throws -> NSRegularExpression {
        var pattern = options.useRegex ? query : NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord { pattern = "\\b(?:\(pattern))\\b" }
        let regexOptions: NSRegularExpression.Options = options.caseSensitive ? [] : .caseInsensitive
        do {
            return try NSRegularExpression(pattern: pattern, options: regexOptions)
        } catch {
            throw SearchError.invalidRegex(error.localizedDescription)
        }
    }

    /// Daftar file teks di bawah root (rekursif, skip folder & file yang
    /// tidak perlu dicari). Urut berdasarkan path supaya hasil stabil.
    private static func listTextFiles(root: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey])
            if values?.isDirectory == true {
                if skippedDirs.contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            if let size = values?.fileSize, size > maxFileSize { continue }
            files.append(url)
        }
        return files.sorted { $0.path < $1.path }
    }

    /// Baca file sebagai teks UTF-8. Return nil untuk file biner / gagal dibaca.
    private static func readText(file: URL) -> String? {
        guard let data = try? Data(contentsOf: file, options: [.mappedIfSafe]) else { return nil }
        // File biner: ada byte NUL di 8 KB pertama.
        let head = data.prefix(8192)
        if head.contains(0) { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func relativePath(of file: URL, root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        if filePath.hasPrefix(rootPath + "/") {
            return String(filePath.dropFirst(rootPath.count + 1))
        }
        return file.lastPathComponent
    }
}
