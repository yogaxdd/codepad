import Foundation

/// Diff baris-per-baris old vs new untuk AI Diff View (v0.4).
/// Algoritma: LCS (Longest Common Subsequence) sederhana, tanpa library luar.
/// Merah = baris lama yang dihapus, hijau = baris baru dari AI,
/// abu-abu = baris yang tidak berubah (seperti diff di VS Code).
enum DiffService {

    enum Kind {
        case unchanged
        case removed   // merah — hasil lama
        case added     // hijau — hasil ubahan AI
    }

    struct DiffLine: Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
        /// Nomor baris di file lama (nil untuk baris added).
        let oldLineNumber: Int?
        /// Nomor baris di file baru (nil untuk baris removed).
        let newLineNumber: Int?
    }

    struct DiffResult {
        let lines: [DiffLine]
        let addedCount: Int
        let removedCount: Int
        /// true kalau salah satu sisi dipotong karena melebihi batas.
        let truncated: Bool
        var hasChanges: Bool { addedCount > 0 || removedCount > 0 }
    }

    /// Batas baris per sisi untuk tabel LCS — 1500 × 1500 sel Int masih
    /// ringan di iPad; file yang lebih besar dipotong (truncated = true)
    /// supaya diff tidak membekukan UI / makan memori.
    static let maxDiffLines = 1500

    /// Pecah teks jadi baris. Teks kosong → 0 baris (bukan 1 baris kosong).
    /// Newline di akhir file tidak dihitung sebagai baris kosong tambahan.
    static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if text.hasSuffix("\n") { lines.removeLast() }
        // Normalisasi \r (file Windows) supaya perbandingan tidak gagal.
        return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    }

    static func diff(old oldText: String, new newText: String) -> DiffResult {
        var oldLines = splitLines(oldText)
        var newLines = splitLines(newText)
        var truncated = false
        if oldLines.count > maxDiffLines || newLines.count > maxDiffLines {
            oldLines = Array(oldLines.prefix(maxDiffLines))
            newLines = Array(newLines.prefix(maxDiffLines))
            truncated = true
        }
        let n = oldLines.count, m = newLines.count
        // Tabel LCS datar (n+1) × (m+1), diisi baris-per-baris.
        var dp = [Int](repeating: 0, count: (n + 1) * (m + 1))
        let width = m + 1
        if n > 0 && m > 0 {
            for i in 1...n {
                for j in 1...m {
                    if oldLines[i - 1] == newLines[j - 1] {
                        dp[i * width + j] = dp[(i - 1) * width + (j - 1)] + 1
                    } else {
                        dp[i * width + j] = max(dp[(i - 1) * width + j],
                                                dp[i * width + (j - 1)])
                    }
                }
            }
        }
        // Backtrack dari (n, m). Kalau seri, dahulukan removed — hasilnya
        // blok merah dulu baru blok hijau, seperti diff di VS Code.
        var lines: [DiffLine] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0 && j > 0 && oldLines[i - 1] == newLines[j - 1] {
                lines.append(DiffLine(kind: .unchanged, text: oldLines[i - 1],
                                      oldLineNumber: i, newLineNumber: j))
                i -= 1; j -= 1
            } else if j > 0 && (i == 0 || dp[i * width + (j - 1)] >= dp[(i - 1) * width + j]) {
                lines.append(DiffLine(kind: .added, text: newLines[j - 1],
                                      oldLineNumber: nil, newLineNumber: j))
                j -= 1
            } else if i > 0 {
                lines.append(DiffLine(kind: .removed, text: oldLines[i - 1],
                                      oldLineNumber: i, newLineNumber: nil))
                i -= 1
            }
        }
        lines.reverse()
        return DiffResult(
            lines: lines,
            addedCount: lines.filter { $0.kind == .added }.count,
            removedCount: lines.filter { $0.kind == .removed }.count,
            truncated: truncated)
    }

    // MARK: - Ambil blok kode dari jawaban AI

    /// Kembalikan isi blok kode ``` TERBESAR dari teks (bukan yang pertama).
    /// Alasan: AI kadang memberi contoh kecil dulu, baru file lengkap —
    /// blok terbesar kemungkinan besar adalah isi file lengkap yang
    /// diminta. Kalau tidak ada blok ``` sama sekali, return nil.
    /// Fence penutup yang hilang tetap diterima (sisa teks dianggap kode).
    static func extractLargestCodeBlock(from text: String) -> String? {
        var blocks: [String] = []
        var rest = text
        while let start = rest.range(of: "```") {
            let afterFence = rest[start.upperBound...]
            let firstLineEnd = afterFence.firstIndex(of: "\n") ?? afterFence.endIndex
            let codeStart = firstLineEnd < afterFence.endIndex
                ? afterFence.index(after: firstLineEnd) : afterFence.endIndex
            let codeRest = String(afterFence[codeStart...])
            if let end = codeRest.range(of: "```") {
                blocks.append(String(codeRest[..<end.lowerBound])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\n")))
                rest = String(codeRest[end.upperBound...])
            } else {
                blocks.append(codeRest.trimmingCharacters(in: CharacterSet(charactersIn: "\n")))
                rest = ""
            }
        }
        return blocks.max(by: { $0.count < $1.count })
    }
}
