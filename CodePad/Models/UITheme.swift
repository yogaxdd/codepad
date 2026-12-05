import SwiftUI

/// Palet warna UI CodePad per tema (v1.7 — tema full UI).
/// Sebelum v1.7, tema (v1.0) hanya mengubah Monaco; SwiftUI selalu
/// gelap Dark+ (#1E1E1E / #252526 / #007ACC). Sekarang tema mengubah
/// JUGA Activity Bar, Sidebar, tab bar, Status Bar, panel AI, dan
/// permukaan utama lainnya — warna diambil dari sini, satu sumber.
///
/// Semua palet di bawah ini GELAP, jadi teks putih/abu yang sudah ada
/// di semua view tetap terbaca. Pengecualian: tema Light ("vs") —
/// Monaco-nya terang tapi chrome SwiftUI tetap memakai palet Dark
/// (vs-dark), supaya tidak ada teks putih di atas latar terang.
/// Dicatat jujur di README.
struct UIPalette {
    let editorBg: UInt
    let sidebarBg: UInt
    let activityBg: UInt
    let statusBg: UInt
    let panelBg: UInt
    let tabBg: UInt
    let tabActiveBg: UInt
    let inputBg: UInt
    let accent: UInt

    var editorBackground: Color { Color(hex: editorBg) }
    var sidebarBackground: Color { Color(hex: sidebarBg) }
    var activityBackground: Color { Color(hex: activityBg) }
    var statusBackground: Color { Color(hex: statusBg) }
    var panelBackground: Color { Color(hex: panelBg) }
    var tabBackground: Color { Color(hex: tabBg) }
    var tabActiveBackground: Color { Color(hex: tabActiveBg) }
    var inputBackground: Color { Color(hex: inputBg) }
    var accentColor: Color { Color(hex: accent) }
}

enum UITheme {
    /// Palet Dark+ lama (v0.1–v1.6) — dipakai tema "vs-dark" dan
    /// sebagai fallback Light ("vs") supaya chrome tetap gelap.
    static let dark = UIPalette(
        editorBg: 0x1E1E1E, sidebarBg: 0x252526, activityBg: 0x333333,
        statusBg: 0x007ACC, panelBg: 0x252526, tabBg: 0x2D2D2D,
        tabActiveBg: 0x1E1E1E, inputBg: 0x2D2D2D, accent: 0x007ACC)

    /// Dark Modern (v1.7, DEFAULT baru untuk user baru) — ala
    /// vscode.dev: editor #1F1F1F, sidebar/status #181818.
    static let darkModern = UIPalette(
        editorBg: 0x1F1F1F, sidebarBg: 0x181818, activityBg: 0x181818,
        statusBg: 0x0078D4, panelBg: 0x1F1F1F, tabBg: 0x181818,
        tabActiveBg: 0x1F1F1F, inputBg: 0x2D2D2D, accent: 0x0078D4)

    /// Monokai — di atas base #272822.
    static let monokai = UIPalette(
        editorBg: 0x272822, sidebarBg: 0x1E1F1C, activityBg: 0x1E1F1C,
        statusBg: 0x414339, panelBg: 0x1E1F1C, tabBg: 0x1E1F1C,
        tabActiveBg: 0x272822, inputBg: 0x3E3D32, accent: 0xA6E22E)

    /// Solarized Dark — di atas base #002B36.
    static let solarizedDark = UIPalette(
        editorBg: 0x002B36, sidebarBg: 0x00212B, activityBg: 0x00212B,
        statusBg: 0x073642, panelBg: 0x00212B, tabBg: 0x00212B,
        tabActiveBg: 0x002B36, inputBg: 0x073642, accent: 0x268BD2)

    /// One Dark Pro (v1.7) — palet One Dark (Atom): editor #282C34.
    static let oneDarkPro = UIPalette(
        editorBg: 0x282C34, sidebarBg: 0x21252B, activityBg: 0x21252B,
        statusBg: 0x21252B, panelBg: 0x21252B, tabBg: 0x21252B,
        tabActiveBg: 0x282C34, inputBg: 0x2C313A, accent: 0x61AFEF)

    /// Palet untuk themeId aktif. "vs" (Light) → palet Dark supaya
    /// chrome tetap gelap dan teks putih tetap terbaca; tema tak
    /// dikenal → Dark Modern (default baru).
    static func palette(for themeId: String) -> UIPalette {
        switch themeId {
        case "vs-dark": return dark
        case "dark-modern": return darkModern
        case "monokai": return monokai
        case "solarized-dark": return solarizedDark
        case "one-dark-pro": return oneDarkPro
        case "vs": return dark
        default: return darkModern
        }
    }
}
