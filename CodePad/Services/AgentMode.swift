import Foundation

/// Agent Mode ala opencode (v1.9, port LuminaCode v2.7) — logika MURNI,
/// tanpa SwiftUI: parsing [READ:]/[RUN:], keamanan perintah, dan
/// eksekusi perintah baca saja. AIAgentPanel memakai ini; runner
/// (LocalJSRunner / LocalPythonRunner / RemoteRunner) TIDAK diubah.
///
/// Aturan keamanan (jujur di UI + README):
/// - [READ:] hanya file DI DALAM root project (path relatif; ".." /
///   path absolut / "~" ditolak). Maks 5 file per ronde, maks 100 ribu
///   karakter per file (sama seperti lampiran @-mention).
/// - [RUN:] perintah baca saja (ls/dir/pwd/cat/type/cd) jalan OTOMATIS
///   tanpa persetujuan — dieksekusi di sini, BUKAN shell iOS (iOS tidak
///   punya shell; perintah ini diimplementasikan sebagai operasi
///   FileManager langsung).
/// - Perintah lain (Python / JS / Remote) minta Izinkan/Tolak dulu.
/// - Perintah shell (Remote) yang mengandung token berbahaya (rm, del,
///   format, mkfs, dd, curl, wget, ssh, …) atau URL DITOLAK mentah —
///   tidak ditanya persetujuan sama sekali. Daftar blokir HANYA berlaku
///   untuk perintah shell; kode Python/JS jalan di sandbox runner yang
///   tidak punya akses file/sistem, jadi tidak dicek token di dalamnya
///   (kalau dicek, `console.log("format")` ikut terblokir — false
///   positive).
/// - Cap anti-bengkak token: struktur folder maks 200 entri, maks 3
///   ronde agent per pesan, maks 3 perintah RUN per ronde, konteks
///   total maks 200 ribu karakter (lebih dari itu isi READ dipotong).
enum AgentMode {
    static let maxTreeEntries = 200
    static let maxReadsPerRound = 5
    static let maxReadChars = 100_000
    static let maxRunsPerRound = 3
    static let maxRounds = 3
    static let maxContextChars = 200_000
    /// Isi `cat` per perintah baca saja — lebih kecil dari lampiran,
    /// supaya output terminal tidak membanjiri konteks.
    static let maxCatChars = 20_000

    /// Perintah baca saja yang auto-jalan (tanpa persetujuan).
    /// Daftar eksplisit — perintah lain TIDAK auto-jalan.
    static let readOnlyFirstWords: Set<String> = ["ls", "dir", "pwd", "cat", "type", "cd"]

    /// Token yang DILARANG di perintah shell (Remote / read-only yang
    /// mengandung metachar): penghapusan, format disk, akses jaringan,
    /// eskalasi hak. Dicek sebagai kata utuh (bukan substring).
    static let blockedTokens: Set<String> = [
        "rm", "del", "format", "mkfs", "dd", "shred", "curl", "wget",
        "nc", "netcat", "ssh", "scp", "ftp", "sftp", "chmod", "chown",
        "kill", "killall", "shutdown", "reboot", "sudo", "su", "rmdir"
    ]

    /// Nama folder yang tidak masuk struktur project (bukan rahasia —
    /// .git/node_modules memang tidak relevan sebagai konteks).
    static let skippedFolderNames: Set<String> = [".git", "node_modules", ".build", "DerivedData"]

    // MARK: - Struktur folder

    /// Daftar file project sebagai teks tree (nama + "/" untuk folder).
    /// Best-effort: folder yang belum di-expand di Explorer punya
    /// children == nil, jadi isinya belum terlihat (sama seperti
    /// flattenedTextFiles di AIAgentPanel). Dibatasi maxTreeEntries.
    static func projectTree(rootItems: [FileItem], maxEntries: Int = maxTreeEntries) -> String {
        var lines: [String] = []
        var count = 0
        func walk(_ items: [FileItem], prefix: String) {
            for it in items {
                if count >= maxEntries { return }
                if it.isDirectory && skippedFolderNames.contains(it.name) { continue }
                lines.append("\(prefix)\(it.isDirectory ? it.name + "/" : it.name)")
                count += 1
                if it.isDirectory { walk(it.children ?? [], prefix: prefix + "  ") }
            }
        }
        walk(rootItems, prefix: "")
        if count >= maxEntries { lines.append("…(dipotong, maks \(maxEntries) entri)") }
        return lines.joined(separator: "\n")
    }

    // MARK: - Parsing [READ:] / [RUN:]

    /// Semua path dari `[READ: path]` di jawaban AI, sesuai urutan.
    static func extractReads(from text: String) -> [String] {
        extractBracketed(from: text, tag: "READ")
    }

    /// Semua perintah dari `[RUN: perintah]` di jawaban AI, sesuai urutan.
    static func extractRuns(from text: String) -> [String] {
        extractBracketed(from: text, tag: "RUN")
    }

    private static func extractBracketed(from text: String, tag: String) -> [String] {
        // Pola: [TAG: isi] — isi = apa pun sampai ] pertama.
        let pattern = "\\[" + tag + ":\\s*([^\\]]+)\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { m in
            guard let r = Range(m.range(at: 1), in: text) else { return nil }
            let value = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
    }

    /// Path relatif → URL di dalam root. Nil kalau: kosong, absolut,
    /// diawali "~", atau lolos ke luar root setelah standardisasi
    /// (mis. "../../etc"). Direktori BOLEH lolos dari sini — pemanggil
    /// yang mengecek apakah itu file atau folder.
    static func resolveReadPath(_ raw: String, rootURL: URL) -> URL? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~") else { return nil }
        let root = rootURL.standardizedFileURL
        let url = root.appendingPathComponent(trimmed).standardizedFileURL
        guard url.path == root.path || url.path.hasPrefix(root.path + "/") else { return nil }
        return url
    }

    /// Baca isi file teks (UTF-8, fallback Latin-1 — sama seperti
    /// readTextContent di AIAgentPanel). Nil kalau bukan file / tidak
    /// bisa dibaca sebagai teks / file biner. Dipotong ke maxReadChars.
    static func readTextFile(at url: URL) -> String? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue else { return nil }
        let raw: String?
        if let content = try? String(contentsOf: url, encoding: .utf8) {
            raw = content
        } else if let data = try? Data(contentsOf: url),
                  !data.prefix(8192).contains(0),
                  let content = String(data: data, encoding: .isoLatin1) {
            raw = content
        } else {
            raw = nil
        }
        guard var content = raw else { return nil }
        if content.count > maxReadChars {
            content = String(content.prefix(maxReadChars)) + "\n…(dipotong, file terlalu besar)"
        }
        return content
    }

    // MARK: - Klasifikasi [RUN:]

    enum RunKind {
        case readOnly
        case python(String)   // kode Python (tanpa awalan python3)
        case js(String)       // kode JS (tanpa awalan node)
        case remote(String)   // perintah shell untuk Remote Runner
    }

    enum RunDecision {
        case blocked(String)  // ditolak mentah, tanpa kartu persetujuan
        case run(RunKind)
    }

    /// Metachar shell — kalau ada di perintah yang kelihatan baca saja,
    /// perintah itu BUKAN lagi baca saja (mis. `cat a.txt; rm -rf x`):
    /// jatuh ke jalur Remote (persetujuan + cek blokir).
    private static func containsShellMetachars(_ cmd: String) -> Bool {
        cmd.contains(";") || cmd.contains("&&") || cmd.contains("||")
            || cmd.contains("|") || cmd.contains(">") || cmd.contains("<")
            || cmd.contains("`") || cmd.contains("$(")
    }

    /// Token berbahaya pertama yang ditemukan sebagai kata utuh, atau nil.
    private static func blockedToken(in cmd: String) -> String? {
        let tokens = cmd.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return tokens.first { blockedTokens.contains($0) }
    }

    /// Klasifikasi satu perintah [RUN:]. Urutan penting: Python/JS dulu
    /// (sandbox, tidak dicek blokir), lalu baca saja, lalu blokir shell.
    static func classifyRun(_ raw: String) -> RunDecision {
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return .blocked("Perintah kosong.") }
        // Python: awalan eksplisit — sisanya kode Python.
        for prefix in ["python3 ", "python ", "py "] where cmd.hasPrefix(prefix) {
            let code = String(cmd.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty else {
                return .blocked("Perintah Python kosong — tulis kodenya setelah python3, mis. [RUN: python3 print(1+1)].")
            }
            return .run(.python(code))
        }
        if cmd == "python" || cmd == "python3" || cmd == "py" {
            return .blocked("Perintah Python kosong — tulis kodenya setelah python3, mis. [RUN: python3 print(1+1)].")
        }
        // JS: awalan node, atau kelihatan seperti kode JS.
        if cmd.hasPrefix("node ") {
            return .run(.js(String(cmd.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        let jsStarts = ["console.", "let ", "const ", "var ", "function ", "print("]
        if jsStarts.contains(where: cmd.hasPrefix) { return .run(.js(cmd)) }
        // Baca saja: kata pertama di daftar eksplisit + tanpa metachar.
        let first = cmd.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        if readOnlyFirstWords.contains(first) {
            if containsShellMetachars(cmd) {
                // Bukan lagi baca saja — jatuh ke jalur Remote di bawah
                // (persetujuan + cek blokir), jangan auto-jalan.
            } else {
                return .run(.readOnly)
            }
        }
        // Jalur shell (Remote): cek blokir dulu, baru boleh (dengan persetujuan).
        if let bad = blockedToken(in: cmd) {
            return .blocked("Perintah mengandung '\(bad)' — tidak diizinkan di Agent Mode (penghapusan / format / akses jaringan dilarang).")
        }
        let lower = cmd.lowercased()
        if lower.contains("http://") || lower.contains("https://") {
            return .blocked("Perintah mengandung URL — akses jaringan dilarang di Agent Mode.")
        }
        return .run(.remote(cmd))
    }

    // MARK: - Eksekusi perintah baca saja (tanpa shell)

    /// Jalankan perintah baca saja sebagai operasi FileManager langsung
    /// (bukan shell — iOS tidak punya shell). Dipanggil hanya untuk
    /// perintah yang classifyRun-nya .readOnly. Return output teks
    /// (satu string, sudah dipotong seperlunya).
    static func executeReadOnly(_ raw: String, rootURL: URL) -> String {
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cmd.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let first = parts.first?.lowercased() else { return "(perintah kosong)" }
        let fm = FileManager.default
        let root = rootURL.standardizedFileURL
        switch first {
        case "pwd":
            return root.path
        case "ls", "dir":
            let target: URL
            if parts.count > 1 {
                guard let resolved = resolveReadPath(parts[1], rootURL: root) else {
                    return "ls: path di luar project: \(parts[1])"
                }
                target = resolved
            } else {
                target = root
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: target.path, isDirectory: &isDir), isDir.boolValue else {
                return "ls: bukan folder: \(parts.count > 1 ? parts[1] : ".")"
            }
            let urls = (try? fm.contentsOfDirectory(at: target, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let sorted = urls.sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
            if sorted.isEmpty { return "(folder kosong)" }
            let lines = sorted.prefix(200).map { url -> String in
                let isD = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                return isD ? url.lastPathComponent + "/" : url.lastPathComponent
            }
            var out = lines.joined(separator: "\n")
            if sorted.count > 200 { out += "\n…(\(sorted.count - 200) entri lagi)" }
            return out
        case "cat", "type":
            guard parts.count > 1 else { return "cat: tulis nama file, mis. cat main.swift" }
            guard let resolved = resolveReadPath(parts[1], rootURL: root) else {
                return "cat: path di luar project: \(parts[1])"
            }
            guard let content = readTextFile(at: resolved) else {
                return "cat: tidak bisa dibaca sebagai teks: \(parts[1])"
            }
            if content.count > maxCatChars {
                return String(content.prefix(maxCatChars)) + "\n…(dipotong, maks \(maxCatChars) karakter)"
            }
            return content
        case "cd":
            guard parts.count > 1 else { return root.path }
            guard let resolved = resolveReadPath(parts[1], rootURL: root) else {
                return "cd: path di luar project: \(parts[1])"
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolved.path, isDirectory: &isDir), isDir.boolValue else {
                return "cd: bukan folder: \(parts[1])"
            }
            // Jujur: Agent Mode tidak menyimpan posisi folder antar
            // perintah — cd hanya memvalidasi. Perintah berikutnya
            // tetap memakai path relatif dari root project.
            return "OK — folder ada: \(resolved.path). Catatan: posisi folder tidak disimpan antar perintah; pakai path relatif dari root di perintah berikutnya."
        default:
            return "Perintah baca saja tidak dikenal: \(first)"
        }
    }
}
