import SwiftUI

/// Terminal panel (bottom) — v0.1: placeholder "Terminal — Coming Soon" ONLY.
/// Scope 28 Nov: Terminal = SOON, bukan v0.1. Tidak ada terminal palsu,
/// tidak ada integrasi SSH / code-server di v0.1. Roadmap: v0.2 = Terminal.
struct TerminalPanel: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TERMINAL").font(.system(size: 11)).foregroundColor(Color(white: 0.75)).tracking(0.5)
                Spacer()
                Button { NotificationCenter.default.post(name: .toggleTerminal, object: nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 11))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "terminal")
                    .foregroundColor(Color(white: 0.5)).font(.system(size: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Terminal — Coming Soon")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text("Terminal hadir di v0.2. Di v0.1, editing file + AI Agent sudah jalan tanpa terminal.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.65))
                }
                Spacer()
            }
            Spacer()
        }
        .padding(12)
        .frame(height: 120)
        .background(Color(hex: 0x1E1E1E))
    }
}
