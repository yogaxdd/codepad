import Foundation

/// One open editor tab. `content` is the in-memory text; `isDirty` tracks
/// unsaved edits (shown as a dot on the tab, like VS Code).
struct EditorTab: Identifiable, Hashable {
    let id = UUID()
    let file: FileItem
    var content: String
    /// v0.3.1: tab preview gambar — content kosong, tidak pernah disimpan
    /// sebagai teks (saveTab menolak tab gambar, supaya file tidak tertimpa).
    var isImage: Bool = false
    /// v1.8: tab preview video (MP4/MOV/M4V) — sama seperti tab gambar:
    /// content kosong, tidak pernah disimpan sebagai teks.
    var isVideo: Bool = false
    /// Ukuran file saat dibuka (byte), ditampilkan di header preview gambar.
    var fileSize: Int64 = 0
    var isDirty: Bool = false
    var cursorLine: Int = 1
    var cursorColumn: Int = 1

    var title: String { file.name }

    var language: String {
        switch file.fileExtension {
        case "swift": return "swift"
        case "js": return "javascript"
        case "ts": return "typescript"
        case "jsx": return "javascript"
        case "tsx": return "typescript"
        case "json": return "json"
        case "html", "htm": return "html"
        case "css": return "css"
        case "py": return "python"
        case "md", "markdown": return "markdown"
        case "sh": return "shell"
        case "xml": return "xml"
        case "yaml", "yml": return "yaml"
        case "c": return "c"
        case "cpp", "cc", "hpp": return "cpp"
        default: return "plaintext"
        }
    }

    static func == (lhs: EditorTab, rhs: EditorTab) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
