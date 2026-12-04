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
            }
            // v1.4: Format Document (Cmd+Shift+F) — formatter bawaan Monaco.
            // v1.5: Go to Line… (Cmd+G) — sheet lompat ke baris.
            CommandMenu("Edit") {
                Button("Format Document") {
                    NotificationCenter.default.post(name: .formatDocument, object: nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Go to Line…") {
                    NotificationCenter.default.post(name: .showGoToLine, object: nil)
                }
                .keyboardShortcut("g", modifiers: .command)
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
