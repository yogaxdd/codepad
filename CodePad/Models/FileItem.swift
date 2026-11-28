import Foundation

/// One node in the Explorer tree. Mirrors VS Code's file tree, backed by
/// the app's sandboxed Documents directory (FileManager, no server needed).
struct FileItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let isDirectory: Bool
    var children: [FileItem]? // nil = not yet expanded / not a folder

    var fileExtension: String { url.pathExtension.lowercased() }

    /// v0.3.1: ekstensi gambar yang dibuka sebagai preview, BUKAN teks.
    /// svg sengaja tidak masuk — svg adalah XML teks, dibuka di Monaco.
    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff"
    ]
    var isImage: Bool { !isDirectory && Self.imageExtensions.contains(fileExtension) }

    /// SF Symbol used in the Explorer, VS Code-style.
    var iconName: String {
        if isDirectory { return "folder.fill" }
        switch fileExtension {
        case "swift": return "swift"
        case "js", "ts", "jsx", "tsx": return "curlybraces"
        case "md", "markdown": return "doc.text"
        case "json": return "curlybraces.square"
        case "html", "htm": return "chevron.left.forwardslash.chevron.right"
        case "css": return "paintbrush"
        case "py": return "terminal"
        case "png", "jpg", "jpeg", "gif", "webp": return "photo"
        default: return "doc"
        }
    }

    var iconColorName: String {
        switch fileExtension {
        case "swift": return "orange"
        case "js", "ts": return "yellow"
        case "md": return "blue"
        case "json": return "yellow"
        default: return "gray"
        }
    }
}
