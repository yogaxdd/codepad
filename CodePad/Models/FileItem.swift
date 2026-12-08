import Foundation
import SwiftUI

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

    /// v1.8: ekstensi video yang dibuka sebagai preview AVPlayer,
    /// BUKAN teks. webm sengaja TIDAK masuk — AVPlayer iOS tidak bisa
    /// memutar WebM; file .webm tetap dibuka sebagai teks/biner.
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    var isVideo: Bool { !isDirectory && Self.videoExtensions.contains(fileExtension) }

    /// SF Symbol untuk file ini (v1.6: didelegasikan ke FileIcon —
    /// mapping lengkap 20+ ekstensi + nama khusus ada di sana).
    var iconName: String {
        if isDirectory { return "folder.fill" }
        return FileIcon.symbolName(forFileName: name)
    }

    /// Warna ikon per tipe file (v1.6) — Swift oranye, JS kuning,
    /// Python biru, HTML oranye-merah, CSS biru, JSON kuning,
    /// Markdown abu-putih, sisanya di FileIcon.
    var iconColor: Color {
        if isDirectory { return .yellow }
        return FileIcon.color(forFileName: name)
    }
}
