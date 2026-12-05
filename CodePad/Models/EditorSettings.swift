import Foundation
import Combine

/// Editor preferences (v1.0): word wrap, minimap, font size, theme.
/// Values live in UserDefaults and apply live to Monaco via
/// MonacoWebView (which reads `EditorSettings.shared` on every update).
/// Singleton — views read `EditorSettings.shared` directly, no
/// @StateObject injection from CodePadApp.
final class EditorSettings: ObservableObject {
    static let shared = EditorSettings()

    /// Tema yang didukung: bawaan "vs-dark" / "vs" + custom
    /// "monokai" / "solarized-dark" (v1.0, di monaco.html) +
    /// "dark-modern" / "one-dark-pro" (v1.7). Tema juga mengubah
    /// SELURUH UI SwiftUI lewat UITheme (bukan cuma Monaco).
    static let supportedThemes = ["vs-dark", "vs", "monokai", "solarized-dark",
                                  "dark-modern", "one-dark-pro"]
    /// Default untuk user BARU (v1.7): Dark Modern. User lama yang
    /// sudah pernah memilih tema TIDAK dipaksa pindah — init di bawah
    /// memakai tema tersimpan kalau ada (lihat komentar init).
    static let defaultTheme = "dark-modern"

    /// Palet UI (Activity Bar / Sidebar / Status Bar / panel) untuk
    /// tema aktif. Light ("vs") memakai palet Dark supaya teks putih
    /// tetap terbaca — dicatat jujur di README.
    var uiTheme: UIPalette { UITheme.palette(for: themeId) }

    static let minFontSize = 12
    static let maxFontSize = 18

    @Published var wordWrap: Bool {
        didSet { UserDefaults.standard.set(wordWrap, forKey: "codepad.editor.wordWrap") }
    }
    @Published var showMinimap: Bool {
        didSet { UserDefaults.standard.set(showMinimap, forKey: "codepad.editor.minimap") }
    }
    @Published var fontSize: Int {
        didSet {
            // Clamp 12...18. Menulis dari dalam didSet sendiri TIDAK
            // memicu didSet lagi (Swift), jadi tidak ada rekursi.
            fontSize = min(Self.maxFontSize, max(Self.minFontSize, fontSize))
            UserDefaults.standard.set(fontSize, forKey: "codepad.editor.fontSize")
        }
    }
    @Published var themeId: String {
        didSet {
            // Tema tak dikenal (mis. dari versi lama) -> fallback vs-dark.
            if !Self.supportedThemes.contains(themeId) { themeId = Self.defaultTheme }
            UserDefaults.standard.set(themeId, forKey: "codepad.editor.theme")
        }
    }
    /// Format on Save (v1.5): kalau ON, FileStore.saveTab menunda tulis
    /// ~0,7 detik dan meminta EditorView memformat dulu (notifikasi
    /// .formatBeforeSave). Default OFF — alur save lama tidak berubah.
    @Published var formatOnSave: Bool {
        didSet { UserDefaults.standard.set(formatOnSave, forKey: "codepad.editor.formatOnSave") }
    }

    private init() {
        let defaults = UserDefaults.standard
        // Bool default true: UserDefaults.bool mengembalikan false kalau
        // key belum ada, jadi cek object(forKey:) dulu (pola AISettings).
        self.wordWrap = defaults.object(forKey: "codepad.editor.wordWrap") == nil
            ? true : defaults.bool(forKey: "codepad.editor.wordWrap")
        self.showMinimap = defaults.object(forKey: "codepad.editor.minimap") == nil
            ? true : defaults.bool(forKey: "codepad.editor.minimap")
        let storedSize = defaults.integer(forKey: "codepad.editor.fontSize")
        self.fontSize = defaults.object(forKey: "codepad.editor.fontSize") == nil
            ? 14 : min(Self.maxFontSize, max(Self.minFontSize, storedSize))
        let storedTheme = defaults.string(forKey: "codepad.editor.theme") ?? Self.defaultTheme
        self.themeId = Self.supportedThemes.contains(storedTheme) ? storedTheme : Self.defaultTheme
        self.formatOnSave = defaults.object(forKey: "codepad.editor.formatOnSave") == nil
            ? false : defaults.bool(forKey: "codepad.editor.formatOnSave")
    }
}
