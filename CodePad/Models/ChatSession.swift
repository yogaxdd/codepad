import Foundation

/// Satu percakapan AI (v1.7 — Riwayat Chat).
/// Sebelum v1.7, riwayat hanya SATU percakapan datar ([ChatEntry],
/// key "codepad.ai.history", maks 50 pesan) — New Chat menghapusnya
/// tanpa bisa kembali. Sekarang percakapan disimpan sebagai sesi-sesi
/// yang bisa dipilih ulang, di-rename, di-pin, dan dihapus.
/// Migrasi: riwayat datar lama (kalau ada) jadi satu sesi berjudul
/// dari pesan user pertamanya.
struct ChatSession: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var isPinned: Bool
    var updatedAt: Date
    var messages: [ChatEntry]

    init(id: UUID = UUID(), title: String, isPinned: Bool = false,
         updatedAt: Date = Date(), messages: [ChatEntry] = []) {
        self.id = id
        self.title = title
        self.isPinned = isPinned
        self.updatedAt = updatedAt
        self.messages = messages
    }

    /// Judul default dari pesan user pertama (maks 40 karakter),
    /// atau "Percakapan baru" kalau belum ada pesan user.
    static func defaultTitle(from messages: [ChatEntry]) -> String {
        if let first = messages.first(where: { $0.role == "user" }) {
            let clean = first.text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            guard !clean.isEmpty else { return "Percakapan baru" }
            return clean.count > 40 ? String(clean.prefix(40)) + "…" : clean
        }
        return "Percakapan baru"
    }
}
