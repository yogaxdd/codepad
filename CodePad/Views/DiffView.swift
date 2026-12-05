import SwiftUI

/// AI Diff View (v0.4) — tampilkan perubahan AI sebagai diff ala VS Code:
/// baris MERAH = hasil lama (dihapus), baris HIJAU = hasil ubahan AI
/// (ditambah), baris abu-abu = tidak berubah. User bisa Accept (terapkan)
/// atau Revert (buang perubahan, file lama tetap utuh).
struct DiffView: View {
    @EnvironmentObject private var fileStore: FileStore
    @Environment(\.dismiss) private var dismiss

    /// Nama file yang diubah (header).
    let fileName: String
    /// Isi file aktif saat tombol "Lihat Diff" ditekan.
    let oldText: String
    /// Isi baru dari AI (blok kode terbesar di jawabannya).
    let newText: String

    @State private var copied = false

    private var result: DiffService.DiffResult {
        DiffService.diff(old: oldText, new: newText)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header: nama file + ringkasan perubahan.
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundColor(Color(white: 0.6))
                Text(fileName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                Text("+\(result.addedCount)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(red: 0.55, green: 0.95, blue: 0.6))
                Text("−\(result.removedCount)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(red: 1.0, green: 0.6, blue: 0.6))
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(hex: 0x252526))
            Divider().background(Color(white: 0.2))

            // Legenda warna.
            HStack(spacing: 12) {
                legendDot(color: Color(red: 0.55, green: 0.2, blue: 0.2), label: "Dihapus (lama)")
                legendDot(color: Color(red: 0.15, green: 0.4, blue: 0.15), label: "Ditambah (AI)")
                legendDot(color: Color(white: 0.3), label: "Tidak berubah")
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundColor(Color(white: 0.65))
            .padding(.horizontal, 14).padding(.vertical, 6)
            Divider().background(Color(white: 0.2))

            if result.truncated {
                Text("File dipotong di \(DiffService.maxDiffLines) baris per sisi supaya diff tidak berat — periksa ujung file secara manual sebelum Accept.")
                    .font(.system(size: 11)).foregroundColor(.orange)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                Divider().background(Color(white: 0.2))
            }

            // Isi diff.
            if !result.hasChanges {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 36)).foregroundColor(.green)
                    Text("Tidak ada perubahan.")
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                    Text("Isi baru dari AI sama persis dengan file aktif.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(result.lines) { line in
                            diffRow(line)
                        }
                    }
                }
            }

            Divider().background(Color(white: 0.2))

            // Tombol aksi: Accept / Revert / Copy.
            HStack(spacing: 10) {
                Button(action: accept) {
                    Label("Accept", systemImage: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(result.hasChanges ? Color.green : Color(white: 0.3))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .disabled(!result.hasChanges)
                .help("Terapkan hasil AI ke file aktif")

                Button(action: { dismiss() }) {
                    Label("Revert", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Color(hex: 0x3D3D3D))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .help("Buang perubahan — file lama tetap utuh")

                Button {
                    UIPasteboard.general.string = newText
                    copied = true
                } label: {
                    Text(copied ? "Disalin!" : "Copy hasil baru")
                        .font(.system(size: 12))
                        .foregroundColor(.blue)
                }
                .buttonStyle(.plain)

                Spacer()
                Text("Accept = ganti isi file dengan hasil AI. Revert = tidak ada yang berubah.")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.55))
                    .lineLimit(2)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(hex: 0x252526))
        }
        .background(Color(hex: 0x1E1E1E))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }

    private func diffRow(_ line: DiffService.DiffLine) -> some View {
        let bg: Color
        let fg: Color
        let sign: String
        switch line.kind {
        case .removed:
            bg = Color(red: 0.24, green: 0.10, blue: 0.10) // #3D1A1A
            fg = Color(red: 1.0, green: 0.65, blue: 0.65)
            sign = "−"
        case .added:
            bg = Color(red: 0.10, green: 0.24, blue: 0.10) // #1A3D1A
            fg = Color(red: 0.6, green: 0.95, blue: 0.65)
            sign = "+"
        case .unchanged:
            bg = Color.clear
            fg = Color(white: 0.7)
            sign = " "
        }
        return HStack(alignment: .top, spacing: 0) {
            Text(sign)
                .frame(width: 18, alignment: .center)
            Text(line.oldLineNumber.map(String.init) ?? "")
                .frame(width: 36, alignment: .trailing)
            Text(line.newLineNumber.map(String.init) ?? "")
                .frame(width: 36, alignment: .trailing)
            Text(line.text.isEmpty ? " " : line.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundColor(fg)
        .padding(.vertical, 1.5)
        .padding(.trailing, 8)
        .background(bg)
        .textSelection(.enabled)
    }

    /// Accept: ganti isi tab aktif dengan hasil AI, tandai dirty,
    /// picu auto-save (kalau ON), tutup sheet. Kalau auto-save OFF,
    /// file di disk baru berubah saat Cmd+S / tap dot di tab.
    /// Revert = jangan tekan Accept, cukup tutup sheet ini.
    /// v1.7: Accept manual juga memicu banner "Urungkan" + garis
    /// hijau inline di editor (notifikasi .aiChangedLines yang sama
    /// seperti auto-apply) — snapshot dibuat applyAIContent.
    private func accept() {
        guard let applied = fileStore.applyAIContent(newText, source: "Diff Accept") else {
            dismiss()
            return
        }
        NotificationCenter.default.post(name: .aiChangedLines, object: nil, userInfo: [
            "added": applied.addedLines, "addedCount": applied.addedCount,
            "removedCount": applied.removedCount, "fileName": fileName,
            "fileURL": fileStore.activeTab?.file.url as Any])
        dismiss()
    }
}
