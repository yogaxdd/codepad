import SwiftUI

/// Go to Symbol (v1.6) — palette "Ctrl+Shift+O" ala VS Code, memakai
/// OutlineService yang sudah ada (v1.4, regex per baris — Swift,
/// JS/TS, Python, Markdown, HTML). Ketik untuk filter, tap / Enter =
/// lompat ke baris itu (mekanisme pendingJumpLine yang sama seperti
/// Outline / Code Search). Kalau file aktif tidak punya simbol (atau
/// bukan file kode yang didukung), tampilkan pesan jujur — jangan list
/// kosong tanpa penjelasan.
struct GoToSymbolView: View {
    /// Simbol file aktif saat sheet dibuka (dihitung pemanggil dari
    /// OutlineService — sheet ini tidak me-recompute sendiri).
    let symbols: [OutlineSymbol]
    var onJump: (OutlineSymbol) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @FocusState private var fieldFocused: Bool

    private var filtered: [OutlineSymbol] {
        guard !filter.trimmingCharacters(in: .whitespaces).isEmpty else { return symbols }
        return symbols.filter {
            $0.name.localizedCaseInsensitiveContains(filter)
                || $0.kind.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet")
                    .foregroundColor(Color(white: 0.6))
                TextField("Filter simbol… (func, class, heading)", text: $filter)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .focused($fieldFocused)
                    .onSubmit { jumpToFirst() }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            Divider().background(Color(white: 0.2))

            if symbols.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 28)).foregroundColor(Color(white: 0.4))
                    Text("Tidak ada simbol di file ini.")
                        .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                        .multilineTextAlignment(.center)
                    Text("Go to Symbol membaca func/class/def/heading — didukung: Swift, JavaScript/TypeScript, Python, Markdown, HTML. File kosong, file bahasa lain, atau file tanpa simbol menampilkan pesan ini.")
                        .font(.system(size: 11)).foregroundColor(Color(white: 0.45))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            } else if filtered.isEmpty {
                Text("Tidak ada simbol yang cocok dengan \"\(filter)\".")
                    .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered) { symbol in
                            Button {
                                onJump(symbol)
                                dismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    Text(symbol.kind)
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundColor(.blue)
                                        .frame(minWidth: 44, alignment: .leading)
                                    Text(symbol.name)
                                        .font(.system(size: 13))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(symbol.line)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(Color(white: 0.5))
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().background(Color(white: 0.12))
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .frame(width: 420)
        .background(Color(hex: 0x252526))
        .cornerRadius(12)
        .onAppear { fieldFocused = true }
    }

    /// Enter = lompat ke simbol pertama yang cocok (seperti Enter di
    /// Command Palette yang memilih hasil pertama).
    private func jumpToFirst() {
        guard let first = filtered.first else { return }
        onJump(first)
        dismiss()
    }
}

extension Notification.Name {
    /// Tampilkan sheet Go to Symbol (v1.6): EditorView menangkap ini.
    /// Dipakai Command Palette + menu Edit Ctrl+Shift+O.
    static let showGoToSymbol = Notification.Name("CodePad.showGoToSymbol")
}
