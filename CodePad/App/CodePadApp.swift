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
            // File — v1.8 "menu lengkap": New File, Open Folder/Recent,
            // Save, Save All (Cmd+Shift+S), Rename (F2), Close Tab.
            CommandMenu("File") {
                // Tanpa shortcut: Cmd+N di iPadOS bisa direbut sistem
                // untuk buka window baru (WindowGroup) — jangan bentrok.
                Button("New File") { _ = fileStore.createUntitledFile() }
                Button("Open Folder…") {
                    NotificationCenter.default.post(name: .openFolderPicker, object: nil)
                }
                Button("Open Recent…") {
                    NotificationCenter.default.post(name: .showRecent, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)
                Button("Save") { fileStore.saveActiveTabCommand() }
                    .keyboardShortcut("s", modifiers: .command)
                // v1.8: Save All — semua tab teks yang dirty, tulis
                // langsung (tanpa tunda format; format hanya untuk tab aktif).
                Button("Save All") { fileStore.saveAllTabs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                // v1.8: Rename File — F2 (tombol F2 ditangani EditorView
                // .onKeyPress; di menu tidak ada shortcut F2 SwiftUI).
                Button("Rename File… (F2)") {
                    NotificationCenter.default.post(name: .showRenameFile, object: nil)
                }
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
            // v1.8: Find (Cmd+F) + Toggle IntelliSense.
            CommandMenu("Edit") {
                Button("Find…") {
                    NotificationCenter.default.post(name: .toggleFind, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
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
                Button("Toggle IntelliSense") {
                    EditorSettings.shared.intelliSense.toggle()
                }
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
            // v1.8: menu Terminal sendiri (sebelumnya Toggle Terminal
            // cuma ada di Command Palette / StatusBar).
            CommandMenu("Terminal") {
                Button("Toggle Terminal") {
                    NotificationCenter.default.post(name: .toggleTerminal, object: nil)
                }
                Button("Run File Aktif") {
                    NotificationCenter.default.post(name: .runActiveFile, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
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
                Button("Toggle AI Panel") {
                    NotificationCenter.default.post(name: .toggleAIPanel, object: nil)
                }
                Button("Toggle Terminal") {
                    NotificationCenter.default.post(name: .toggleTerminal, object: nil)
                }
                // v1.8: Toggle Problems + Zoom font.
                Button("Toggle Problems") {
                    NotificationCenter.default.post(name: .toggleProblems, object: nil)
                }
                Button("Toggle Split Editor") {
                    NotificationCenter.default.post(name: .toggleSplitEditor, object: nil)
                }
                Button("Zoom In") { EditorSettings.shared.zoomIn() }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out") { EditorSettings.shared.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Reset Zoom") { EditorSettings.shared.resetZoom() }
                    .keyboardShortcut("0", modifiers: .command)
                // v1.4: Zen Mode — editor fullscreen tanpa panel.
                Button("Toggle Zen Mode") {
                    NotificationCenter.default.post(name: .toggleZenMode, object: nil)
                }
            }
            // v1.8: menu Help — Tentang (buka Settings, seksi Tentang
            // berisi riwayat versi + apa yang baru di v1.8).
            CommandMenu("Help") {
                Button("Tentang CodePad") {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                }
            }
        }
    }
}
