import SwiftUI

/// VS Code Status Bar — bottom, blue #007ACC, white 12pt text.
/// Left: branch + errors/warnings. Right: Ln/Col, language, encoding, tab size.
struct StatusBar: View {
    @EnvironmentObject private var fileStore: FileStore

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 11))
                Text("main").font(.system(size: 12))
            }
            HStack(spacing: 4) {
                Image(systemName: "xmark.circle").font(.system(size: 11))
                Text("0")
                Image(systemName: "exclamationmark.triangle").font(.system(size: 11))
                Text("0")
            }
            .font(.system(size: 12))
            Spacer()
            if let tab = fileStore.activeTab {
                Text("Ln \(tab.cursorLine), Col \(tab.cursorColumn)")
                Text(tab.language.capitalized)
            } else {
                Text("Tidak ada file aktif")
            }
            Text("UTF-8")
            Text("Spaces: 2")
            Button { NotificationCenter.default.post(name: .toggleTerminal, object: nil) } label: {
                Image(systemName: "terminal").font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Toggle Terminal")
        }
        .font(.system(size: 12))
        .foregroundColor(.white)
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Color(hex: 0x007ACC))
    }
}
