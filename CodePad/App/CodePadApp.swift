import SwiftUI

@main
struct CodePadApp: App {
    @StateObject private var fileStore = FileStore()
    @StateObject private var aiSettings = AISettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(fileStore)
                .environmentObject(aiSettings)
                .preferredColorScheme(.dark)
        }
        .commands {
            // Cmd+S — save active tab. Cmd+P — Command Palette. Cmd+, — Settings.
            CommandMenu("File") {
                Button("Save") { fileStore.saveActiveTabCommand() }
                    .keyboardShortcut("s", modifiers: .command)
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
            }
        }
    }
}
