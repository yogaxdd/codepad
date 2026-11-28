import SwiftUI

/// Editor area: tab bar on top (VS Code style) + Monaco editor below.
/// The WKWebView instance is kept in a shared holder so AIAgentPanel can
/// call insertText on the same web view.
struct EditorView: View {
    @EnvironmentObject private var fileStore: FileStore

    var body: some View {
        VStack(spacing: 0) {
            // --- Tab bar ---
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(fileStore.openTabs) { tab in
                        EditorTabView(tab: tab, isActive: tab.id == fileStore.activeTabID)
                    }
                    if fileStore.openTabs.isEmpty {
                        Text("Tidak ada file terbuka — pilih file di Explorer.")
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.55))
                            .padding(.horizontal, 12)
                            .frame(height: 35)
                    }
                }
            }
            .frame(height: 35)
            .background(Color(hex: 0x252526))
            Divider().background(Color(white: 0.15))

            // --- Editor ---
            if let tab = fileStore.activeTab {
                MonacoWebView(
                    text: Binding(
                        get: { tab.content },
                        set: { _ in }
                    ),
                    language: tab.language,
                    onTextChange: { newText in fileStore.updateActiveTabContent(newText) },
                    onCursorChange: { line, col in
                        guard var t = fileStore.activeTab else { return }
                        t.cursorLine = line; t.cursorColumn = col
                        fileStore.activeTab = t
                    },
                    revealLine: fileStore.pendingJumpLine,
                    onRevealConsumed: { fileStore.pendingJumpLine = nil }
                )
                .background(Color(hex: 0x1E1E1E))
            } else {
                // VS Code empty-editor welcome screen.
                VStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 48)).foregroundColor(Color(white: 0.3))
                    Text("CodePad v0.3").font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                    Text("Buka file dari Explorer, atau tekan Cmd+P untuk mencari file.")
                        .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                    Text("AI Agent: ikon sparkles di kiri • Settings: Cmd+,")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1E1E1E))
            }
        }
    }
}

private struct EditorTabView: View {
    @EnvironmentObject private var fileStore: FileStore
    let tab: EditorTab
    let isActive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: tab.file.iconName).font(.system(size: 11)).foregroundColor(.blue)
            Text(tab.title).font(.system(size: 12)).foregroundColor(.white).lineLimit(1)
            if tab.isDirty {
                // Dot 10pt ala VS Code — BISA DI-TAP untuk menyimpan file ini.
                // Kalau tab ditutup lewat X, closeTab() menyimpan dulu.
                Button { fileStore.saveTab(tab) } label: {
                    Circle().fill(Color.white).frame(width: 10, height: 10)
                }
                .buttonStyle(.plain)
                .frame(width: 16, height: 16)
                .help("Belum tersimpan — tap untuk menyimpan \(tab.title)")
            } else {
                Button { fileStore.closeTab(tab) } label: {
                    Image(systemName: "xmark").font(.system(size: 9)).foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 35)
        .background(isActive ? Color(hex: 0x1E1E1E) : Color(hex: 0x2D2D2D))
        .onTapGesture { fileStore.activeTabID = tab.id }
    }
}
