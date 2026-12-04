import SwiftUI

/// Sheet "Go to Line…" (v1.5) — dibuka dari Command Palette
/// ("Go to Line…") atau Cmd+G. Ketik nomor baris, Enter / tombol Go =
/// lompat (clamp 1..lineCount, juga di-clamp di monaco.html).
/// Mode ":N" di Command Palette tetap ada; sheet ini jalur yang lebih
/// eksplisit dengan jumlah baris file yang terlihat.
struct GoToLineView: View {
    /// Jumlah baris file aktif (dihitung Swift dari tab.content).
    let lineCount: Int
    var onGo: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 16) {
            Text("Go to Line")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
            TextField("Nomor baris", text: $text)
                .font(.system(size: 16, design: .monospaced))
                .foregroundColor(.white)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.numberPad)
                .autocorrectionDisabled()
                .focused($fieldFocused)
                .onSubmit { go() }
            Text("dari 1–\(lineCount) baris")
                .font(.system(size: 12))
                .foregroundColor(Color(white: 0.6))
            HStack(spacing: 12) {
                Button("Batal") { dismiss() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(white: 0.7))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color(white: 0.2))
                    .cornerRadius(8)
                    .buttonStyle(.plain)
                Button("Go") { go() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24).padding(.vertical, 8)
                    .background(Color(hex: 0x007ACC))
                    .cornerRadius(8)
                    .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(width: 320)
        .background(Color(hex: 0x252526))
        .cornerRadius(12)
        .onAppear { fieldFocused = true }
    }

    private func go() {
        guard let n = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              n >= 1 else { return }
        onGo(min(n, max(1, lineCount)))
        dismiss()
    }
}

extension Notification.Name {
    /// Tampilkan sheet Go to Line (v1.5): EditorView menangkap ini.
    /// Dipakai Command Palette + menu Edit Cmd+G.
    static let showGoToLine = Notification.Name("CodePad.showGoToLine")
}
