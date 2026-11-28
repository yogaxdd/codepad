import SwiftUI

/// Render Markdown AI secukupnya, tanpa dependensi luar.
/// Masalah yang diperbaiki (v0.3.2): jawaban AI tampil mentah dengan
/// tanda **bold** dan `kode` yang kelihatan — sekarang dirender beneran.
///
/// Yang didukung:
/// - Blok kode ```lang ... ``` → kotak gelap, font monospace, tombol Copy.
/// - Inline: **tebal**, *miring*, `kode`, [link](url) → AttributedString.
/// - Paragraf, list "- " / "1. ", heading # → AttributedString (full markdown).
/// Yang TIDAK didukung: tabel, gambar, HTML — tampil sebagai teks biasa.
struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks, id: \.id) { block in
                switch block.kind {
                case .code(let lang, let code):
                    codeBlock(lang: lang, code: code)
                case .text(let content):
                    renderedText(content)
                }
            }
        }
    }

    // MARK: - Blok

    private struct Block: Identifiable {
        enum Kind {
            case code(lang: String, code: String)
            case text(String)
        }
        let id = UUID()
        let kind: Kind
    }

    /// Pecah teks jadi blok kode (```) dan blok teks biasa.
    private var blocks: [Block] {
        var result: [Block] = []
        var rest = text
        while let start = rest.range(of: "```") {
            let before = String(rest[..<start.lowerBound])
            if !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.append(Block(kind: .text(before)))
            }
            let afterFence = rest[start.upperBound...]
            // Baris pertama setelah ``` adalah nama bahasa (boleh kosong).
            let firstLineEnd = afterFence.firstIndex(of: "\n") ?? afterFence.endIndex
            let lang = String(afterFence[..<firstLineEnd]).trimmingCharacters(in: .whitespaces)
            let codeStart = firstLineEnd < afterFence.endIndex
                ? afterFence.index(after: firstLineEnd) : afterFence.endIndex
            let codeRest = String(afterFence[codeStart...])
            if let end = codeRest.range(of: "```") {
                let code = String(codeRest[..<end.lowerBound])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
                result.append(Block(kind: .code(lang: lang, code: code)))
                rest = String(codeRest[end.upperBound...])
            } else {
                // Fence penutup tidak ada — sisa teks dianggap kode.
                result.append(Block(kind: .code(lang: lang, code: codeRest)))
                rest = ""
            }
        }
        if !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(Block(kind: .text(rest)))
        }
        return result
    }

    // MARK: - Render

    private func renderedText(_ content: String) -> some View {
        // Full markdown (paragraf, list, heading, bold/italic/inline code).
        // Kalau gagal parse, fallback ke teks biasa — jangan crash.
        Group {
            if let attributed = try? AttributedString(
                markdown: content,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .full)) {
                Text(attributed)
            } else {
                Text(content)
            }
        }
        .font(.system(size: 13))
        .foregroundColor(.white)
        .textSelection(.enabled)
    }

    private func codeBlock(lang: String, code: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(lang.isEmpty ? "code" : lang)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(white: 0.55))
                Spacer()
                Button("Copy") { UIPasteboard.general.string = code }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundColor(.blue)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color(hex: 0x2D2D2D))
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Color(white: 0.9))
                    .textSelection(.enabled)
                    .padding(8)
            }
        }
        .background(Color(hex: 0x1E1E1E))
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.2), lineWidth: 1))
    }
}
