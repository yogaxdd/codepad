import Foundation

/// Satu simbol di Outline (v1.4) — fungsi, class, struct, heading, dll.
/// `kind` adalah label pendek ("func", "class", "heading", …) yang
/// ditampilkan sebagai badge di panel Outline.
struct OutlineSymbol: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let kind: String
    /// Baris 1-based di file.
    let line: Int
}

/// Parse konten file aktif jadi daftar simbol (v1.4), murni regex per
/// baris — tanpa parser bahasa beneran. Didukung dengan benar:
/// Swift, JavaScript/TypeScript, Python, Markdown, HTML (h1–h6).
/// Bahasa lain → list kosong (jangan ngarang simbol).
///
/// Batasan jujur: regex bisa salah tangkap kalau kata kunci muncul di
/// dalam string atau komentar multi-baris. Yang dihindari: baris yang
/// jelas-jelas komentar satu baris (// atau #) di bahasa kode — tapi
/// komentar blok /* … */ tidak dilacak, jadi simbol di dalamnya bisa
/// ikut muncul. Dicatat di README.
enum OutlineService {
    /// Ekstensi yang didukung (v1.6: dipindah ke sini dari OutlineView
    /// supaya Go to Symbol memakai daftar yang sama — satu sumber).
    static let supportedExtensions: Set<String> = [
        "swift", "js", "ts", "jsx", "tsx", "py",
        "md", "markdown", "html", "htm",
    ]

    /// Maksimal baris yang di-parse (file raksasa tetap cepat).
    static let maxLines = 5000
    /// Maksimal simbol yang dikembalikan.
    static let maxSymbols = 500

    /// Simbol untuk file aktif. `fileExtension` dari FileItem/ EditorTab
    /// ("swift", "js", "py", "md", "html", …), `content` isi tab.
    static func symbols(fileExtension ext: String, content: String) -> [OutlineSymbol] {
        let lines = content.components(separatedBy: "\n")
        guard !lines.isEmpty else { return [] }
        switch ext.lowercased() {
        case "swift": return parseSwift(lines)
        case "js", "ts", "jsx", "tsx", "javascript", "typescript": return parseJS(lines)
        case "py", "python": return parsePython(lines)
        case "md", "markdown": return parseMarkdown(lines)
        case "html", "htm": return parseHTML(lines)
        default: return []
        }
    }

    // MARK: - Helpers

    /// Cari semua match regex di satu baris; kembalikan capture group
    /// ke-`group` untuk match pertama, nil kalau tidak cocok.
    private static func firstMatch(_ pattern: String, in line: String, group: Int = 1) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              match.numberOfRanges > group,
              let capture = Range(match.range(at: group), in: line) else { return nil }
        return String(line[capture])
    }

    private static func matches(_ pattern: String, in line: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        return regex.firstMatch(in: line, range: range) != nil
    }

    /// Baris komentar satu baris (// atau * di Swift/JS, # di Python).
    private static func isLineComment(_ trimmed: String, hash: Bool = false) -> Bool {
        if trimmed.hasPrefix("//") || trimmed.hasPrefix("*") { return true }
        if hash && trimmed.hasPrefix("#") { return true }
        return false
    }

    // MARK: - Swift

    private static func parseSwift(_ lines: [String]) -> [OutlineSymbol] {
        var result: [OutlineSymbol] = []
        // func / class / struct / enum / protocol / extension / actor,
        // dengan modifier akses opsional di depan.
        let pattern = #"^(?:(?:public|private|fileprivate|internal|open)\s+)?(func|class|struct|enum|protocol|extension|actor)\s+([A-Za-z_][A-Za-z0-9_]*)"#
        for (index, raw) in lines.prefix(maxLines).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !isLineComment(line) else { continue }
            guard let regex = try? NSRegularExpression(pattern: pattern) else { break }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  match.numberOfRanges > 2,
                  let kindRange = Range(match.range(at: 1), in: line),
                  let nameRange = Range(match.range(at: 2), in: line) else { continue }
            result.append(OutlineSymbol(name: String(line[nameRange]),
                                        kind: String(line[kindRange]),
                                        line: index + 1))
            if result.count >= maxSymbols { break }
        }
        return result
    }

    // MARK: - JavaScript / TypeScript

    private static func parseJS(_ lines: [String]) -> [OutlineSymbol] {
        var result: [OutlineSymbol] = []
        // Urutan penting: function declaration, class, const arrow,
        // const function-expression. Satu simbol per baris (yang pertama cocok).
        let patterns: [(String, String)] = [
            // function greet(...) / export async function load(...)
            (#"^(?:export\s+)?(?:default\s+)?(?:async\s+)?function\s+([A-Za-z_$][A-Za-z0-9_$]*)"#, "func"),
            // class Player / export default class App
            (#"^(?:export\s+)?(?:default\s+)?class\s+([A-Za-z_$][A-Za-z0-9_$]*)"#, "class"),
            // const greet = (name) => ... / const load = async () => ...
            (#"^(?:export\s+)?const\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][A-Za-z0-9_$]*)\s*=>"#, "func"),
            // const greet = function(...) / const load = async function(...)
            (#"^(?:export\s+)?const\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*=\s*(?:async\s*)?function\b"#, "func"),
        ]
        for (index, raw) in lines.prefix(maxLines).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !isLineComment(line) else { continue }
            for (pattern, kind) in patterns {
                if let name = firstMatch(pattern, in: line) {
                    result.append(OutlineSymbol(name: name, kind: kind, line: index + 1))
                    break
                }
            }
            if result.count >= maxSymbols { break }
        }
        return result
    }

    // MARK: - Python

    private static func parsePython(_ lines: [String]) -> [OutlineSymbol] {
        var result: [OutlineSymbol] = []
        // def greet(...): / class Player: — indentasi diabaikan (flat list).
        let pattern = #"^\s*(def|class)\s+([A-Za-z_][A-Za-z0-9_]*)"#
        for (index, raw) in lines.prefix(maxLines).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !isLineComment(line, hash: true) else { continue }
            guard let regex = try? NSRegularExpression(pattern: pattern) else { break }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  match.numberOfRanges > 2,
                  let kindRange = Range(match.range(at: 1), in: line),
                  let nameRange = Range(match.range(at: 2), in: line) else { continue }
            result.append(OutlineSymbol(name: String(line[nameRange]),
                                        kind: String(line[kindRange]),
                                        line: index + 1))
            if result.count >= maxSymbols { break }
        }
        return result
    }

    // MARK: - Markdown

    private static func parseMarkdown(_ lines: [String]) -> [OutlineSymbol] {
        var result: [OutlineSymbol] = []
        // # Judul / ## Sub-judul — trailing # di ujung dibuang.
        let pattern = #"^(#{1,6})\s+(.+?)\s*#*\s*$"#
        for (index, raw) in lines.prefix(maxLines).enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { break }
            let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
            guard let match = regex.firstMatch(in: raw, range: range),
                  match.numberOfRanges > 2,
                  let nameRange = Range(match.range(at: 2), in: raw) else { continue }
            let name = String(raw[nameRange]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            result.append(OutlineSymbol(name: name, kind: "heading", line: index + 1))
            if result.count >= maxSymbols { break }
        }
        return result
    }

    // MARK: - HTML

    private static func parseHTML(_ lines: [String]) -> [OutlineSymbol] {
        var result: [OutlineSymbol] = []
        // <h1>Judul</h1> — boleh ada atribut di tag pembuka; isi harus
        // teks polos di baris yang sama (tag h yang multi-baris dilewati).
        let pattern = #"<h([1-6])\b[^>]*>([^<]{1,80})</h[1-6]>"#
        for (index, raw) in lines.prefix(maxLines).enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { break }
            let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
            guard let match = regex.firstMatch(in: raw, range: range),
                  match.numberOfRanges > 2,
                  let nameRange = Range(match.range(at: 2), in: raw) else { continue }
            let name = String(raw[nameRange]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            result.append(OutlineSymbol(name: name, kind: "heading", line: index + 1))
            if result.count >= maxSymbols { break }
        }
        return result
    }
}
