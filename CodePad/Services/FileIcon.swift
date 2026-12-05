import SwiftUI

/// Ikon + warna file per ekstensi (v1.6) — dipakai di semua tempat yang
/// menampilkan file: Explorer, tab editor, hasil Search, breadcrumbs
/// (lewat FileItem), Recent di Welcome page, tab bar mini Split Editor,
/// hasil Command Palette, dan @-mention di AI Agent.
///
/// HANYA memakai SF Symbol yang benar-benar ada di iOS 17+ — symbol
/// yang tidak ada tampil sebagai kotak kosong di device, jadi mapping
/// di sini sengaja konservatif: bahasa kode → "curlybraces",
/// format teks → "doc.text"/"doc.plaintext", shell → "terminal",
/// media → "photo"/"film"/"music.note". Warna mengikuti konvensi
/// umum (Swift oranye, JS kuning, Python biru, HTML oranye-merah,
/// CSS biru, JSON kuning, Markdown abu-putih) — warna muted sistem,
/// bukan neon.
enum FileIcon {

    /// Simbol untuk satu nama file (cek nama khusus dulu — Dockerfile,
    /// Makefile, .gitignore, .env — baru ekstensi).
    static func symbolName(forFileName name: String) -> String {
        let lower = name.lowercased()
        switch lower {
        case "dockerfile": return "shippingbox"
        case "makefile", "cmakelists.txt": return "hammer"
        case ".gitignore", ".gitattributes": return "eye.slash"
        case ".env": return "key"
        default: break
        }
        if lower.hasPrefix(".env.") { return "key" }
        let ext = (name as NSString).pathExtension.lowercased()
        return symbolName(forExtension: ext)
    }

    /// Simbol untuk satu ekstensi (tanpa titik, huruf kecil).
    static func symbolName(forExtension ext: String) -> String {
        switch ext {
        case "swift": return "swift"
        case "js", "jsx", "ts", "tsx", "c", "h", "cpp", "hpp", "m", "mm",
             "java", "kt", "kts", "php", "go", "rs", "rb", "cs":
            return "curlybraces"
        case "py": return "terminal"
        case "html", "htm": return "chevron.left.forwardslash.chevron.right"
        case "css", "scss", "less": return "paintbrush"
        case "json": return "curlybraces.square"
        case "md", "markdown", "xml", "xsl", "yaml", "yml": return "doc.text"
        case "txt", "log": return "doc.plaintext"
        case "sh", "bash", "zsh": return "terminal"
        case "sql": return "tablecells"
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "heif",
             "bmp", "tif", "tiff": return "photo"
        case "svg": return "doc.text"
        case "mp3", "wav", "ogg", "flac": return "music.note"
        case "mp4", "mov", "mkv": return "film"
        case "pdf": return "doc.richtext"
        case "zip", "tar", "gz": return "archivebox"
        case "lock": return "lock"
        default: return "doc"
        }
    }

    /// Warna untuk satu nama file.
    static func color(forFileName name: String) -> Color {
        let lower = name.lowercased()
        switch lower {
        case "dockerfile": return .blue
        case "makefile", "cmakelists.txt": return Color(white: 0.7)
        case ".gitignore", ".gitattributes": return Color(white: 0.55)
        case ".env": return .yellow
        default: break
        }
        if lower.hasPrefix(".env.") { return .yellow }
        let ext = (name as NSString).pathExtension.lowercased()
        return color(forExtension: ext)
    }

    /// Warna untuk satu ekstensi.
    static func color(forExtension ext: String) -> Color {
        switch ext {
        case "swift": return .orange
        case "js", "jsx", "json": return .yellow
        case "ts", "tsx": return .blue
        case "py": return .blue
        case "html", "htm": return Color(red: 0.9, green: 0.4, blue: 0.15)
        case "css", "scss", "less": return .blue
        case "md", "markdown", "txt", "log": return Color(white: 0.75)
        case "xml", "xsl": return Color(white: 0.8)
        case "yaml", "yml": return .purple
        case "sh", "bash", "zsh": return .green
        case "sql": return .blue
        case "go": return .cyan
        case "rs": return .orange
        case "java", "rb": return .red
        case "kt", "kts": return .purple
        case "php": return .indigo
        case "c", "h", "cpp", "hpp", "m", "mm", "cs": return .blue
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "heif",
             "bmp", "tif", "tiff": return .purple
        case "svg": return Color(white: 0.8)
        case "mp3", "wav", "ogg", "flac", "mp4", "mov", "mkv": return .pink
        case "pdf": return .red
        case "zip", "tar", "gz", "lock": return Color(white: 0.6)
        default: return Color(white: 0.7)
        }
    }
}
