import SwiftUI

@main
struct CodePadApp: App {
    @StateObject private var fileStore = FileStore()
    @StateObject private var aiSettings = AISettings()
    @StateObject private var liveServer = LiveServer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(fileStore)
                .environmentObject(aiSettings)
                .environmentObject(liveServer)
                .preferredColorScheme(.dark)
        }
        .commands {
            // Cmd+S — save active tab. Cmd+P — Command Palette. Cmd+, — Settings.
            CommandMenu("File") {
                Button("Save") { fileStore.saveActiveTabCommand() }
                    .keyboardShortcut("s", modifiers: .command)
                // v1.6: Close Tab (Cmd+W) — bug LuminaCode ("udah ku
                // close semua kok masih kebuka kode"): tab aktif ditutup,
                // tab terakhir → editor bersih + Welcome page. Tab dirty
                // disimpan dulu (sama seperti tombol X, tanpa dialog).
                // Catatan: Cmd+W di iPadOS bisa direbut sistem untuk
                // menutup window di beberapa versi — kalau Cmd+W tidak
                // bereaksi, pakai Command Palette "Close Tab" (jalan
                // tanpa keyboard shortcut).
                Button("Close Tab") { fileStore.closeActiveTab() }
                    .keyboardShortcut("w", modifiers: .command)
            }
            // v1.4: Format Document (Cmd+Shift+F) — formatter bawaan Monaco.
            // v1.5: Go to Line… (Cmd+G) — sheet lompat ke baris.
            // v1.6: Go to Symbol… (Ctrl+Shift+O) — palette simbol file aktif.
            CommandMenu("Edit") {
                Button("Format Document") {
                    NotificationCenter.default.post(name: .formatDocument, object: nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Go to Line…") {
                    NotificationCenter.default.post(name: .showGoToLine, object: nil)
                }
                .keyboardShortcut("g", modifiers: .command)
                Button("Go to Symbol…") {
                    NotificationCenter.default.post(name: .showGoToSymbol, object: nil)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            // v1.1: Go Live — jalankan Live Server untuk file HTML aktif.
            // v1.2: Run File Aktif (.js/.py) + Terminal.
            CommandMenu("Run") {
                Button("Run File Aktif") {
                    NotificationCenter.default.post(name: .runActiveFile, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Go Live") {
                    NotificationCenter.default.post(name: .goLive, object: nil)
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Stop Live Server") {
                    NotificationCenter.default.post(name: .stopLiveServer, object: nil)
                }
            }
            CommandMenu("View") {
                Button("Command Palette…") {
                    NotificationCenter.default.post(name: .openCommandPalette, object: nil)
                }
                .keyboardShortcut("p", modifiers: .command)
                Button("Settings…") {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
                // v1.4: Zen Mode — editor fullscreen tanpa panel.
                Button("Toggle Zen Mode") {
                    NotificationCenter.default.post(name: .toggleZenMode, object: nil)
                }
            }
        }
    }
}
