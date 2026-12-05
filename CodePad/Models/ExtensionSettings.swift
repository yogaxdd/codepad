import Foundation
import Combine

/// Settings untuk 4 built-in extension CodePad (v1.0).
/// Semua nilai hidup di UserDefaults — sama seperti AISettings.
/// BUKAN Marketplace VS Code: hanya 4 extension bawaan yang benar-benar
/// jalan (Theme Pack, Snippet Pack, Word Count, TODO Highlighter).
///
/// Tema editor dibaca editor lain dari key "codepad.editor.theme"
/// (nilai "vs-dark" / "vs" / "monokai" / "solarized-dark") dan diterapkan
/// lewat window.setEditorTheme di monaco.html — file ini hanya menyimpan
/// key-nya, tidak menyentuh monaco.html.
final class ExtensionSettings: ObservableObject {
    static let shared = ExtensionSettings()

    static let themeKey = "codepad.editor.theme"
    static let defaultTheme = "dark-modern"
    /// ID tema yang dikenal monaco.html. Nilai di luar daftar ini
    /// dimigrasikan ke default supaya editor tidak dapat tema asing.
    /// v1.7: + "dark-modern" / "one-dark-pro" (sama seperti
    /// EditorSettings.supportedThemes).
    static let knownThemes = ["vs-dark", "vs", "monokai", "solarized-dark",
                              "dark-modern", "one-dark-pro"]

    @Published var themePackEnabled: Bool {
        didSet {
            UserDefaults.standard.set(themePackEnabled, forKey: "codepad.ext.themePack")
            // Theme Pack dimatikan → tema kembali ke default.
            if !themePackEnabled { themeId = Self.defaultTheme }
        }
    }
    @Published var themeId: String {
        didSet { UserDefaults.standard.set(themeId, forKey: Self.themeKey) }
    }
    @Published var snippetPackEnabled: Bool {
        didSet { UserDefaults.standard.set(snippetPackEnabled, forKey: "codepad.ext.snippets") }
    }
    @Published var wordCountEnabled: Bool {
        didSet { UserDefaults.standard.set(wordCountEnabled, forKey: "codepad.ext.wordCount") }
    }
    @Published var todoEnabled: Bool {
        didSet { UserDefaults.standard.set(todoEnabled, forKey: "codepad.ext.todo") }
    }

    private init() {
        // Default ON on first launch: UserDefaults.bool returns false when
        // the key does not exist, so treat "never set" as true.
        func boolDefaultTrue(_ key: String) -> Bool {
            UserDefaults.standard.object(forKey: key) == nil
                ? true
                : UserDefaults.standard.bool(forKey: key)
        }
        self.themePackEnabled = boolDefaultTrue("codepad.ext.themePack")
        let storedTheme = UserDefaults.standard.string(forKey: Self.themeKey) ?? ""
        self.themeId = Self.knownThemes.contains(storedTheme) ? storedTheme : Self.defaultTheme
        self.snippetPackEnabled = boolDefaultTrue("codepad.ext.snippets")
        self.wordCountEnabled = boolDefaultTrue("codepad.ext.wordCount")
        self.todoEnabled = boolDefaultTrue("codepad.ext.todo")
    }

    // MARK: - Word Count (dipakai StatusBar)

    /// Hitung baris / kata / karakter dari isi file aktif.
    /// Dipanggil StatusBar sebagai `ExtensionSettings.wordCounts(for:)` —
    /// tanpa perlu instance, tanpa import aneh.
    /// - lines: jumlah baris ("\n" terakhir tetap dihitung sebagai baris
    ///   baru, sama seperti VS Code). Teks kosong = 0 baris.
    /// - words: potongan yang dipisah whitespace (spasi / tab / newline).
    /// - characters: jumlah Character (grapheme cluster) Swift.
    static func wordCounts(for text: String) -> (lines: Int, words: Int, characters: Int) {
        guard !text.isEmpty else { return (0, 0, 0) }
        let lines = text.components(separatedBy: "\n").count
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        return (lines, words, text.count)
    }
}
