import SwiftUI

/// Panel Outline (v1.4) — daftar simbol file aktif (func, class, struct,
/// heading, …) dari OutlineService. Tap simbol → lompat ke baris itu di
/// editor (mekanisme pendingJumpLine yang sama seperti Code Search).
/// Di-parse ulang saat tab aktif berubah dan saat file disimpan
/// (lastSavedAt) — BUKAN tiap keystroke, supaya tidak berat.
struct OutlineView: View {
    @EnvironmentObject private var fileStore: FileStore
    @State private var symbols: [OutlineSymbol] = []

    /// Bahasa yang didukung OutlineService (sisanya: list kosong).
    private static let supportedExtensions: Set<String> = [
        "swift", "js", "ts", "jsx", "tsx", "py",
        "md", "markdown", "html", "htm",
    ]

    var body: some View {
        Group {
            if let tab = fileStore.activeTab, !tab.isImage {
                if Self.supportedExtensions.contains(tab.file.fileExtension) {
                    if symbols.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 28)).foregroundColor(Color(white: 0.4))
                            Text("Tidak ada simbol di \(tab.title).")
                                .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                                .multilineTextAlignment(.center)
                            Text("Outline membaca func/class/def/heading dari isi file.")
                                .font(.system(size: 11)).foregroundColor(Color(white: 0.45))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(symbols) { symbol in
                                    Button {
                                        fileStore.openFileAtLine(tab.file, line: symbol.line)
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
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 28)).foregroundColor(Color(white: 0.4))
                        Text("Outline belum mendukung .\(tab.file.fileExtension).")
                            .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                            .multilineTextAlignment(.center)
                        Text("Didukung: Swift, JavaScript/TypeScript, Python, Markdown, HTML.")
                            .font(.system(size: 11)).foregroundColor(Color(white: 0.45))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 28)).foregroundColor(Color(white: 0.4))
                    Text("Buka file dulu untuk melihat Outline.")
                        .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }
        }
        .onAppear { recompute() }
        .onChange(of: fileStore.activeTabID) { _, _ in recompute() }
        .onChange(of: fileStore.lastSavedAt) { _, _ in recompute() }
    }

    private func recompute() {
        guard let tab = fileStore.activeTab, !tab.isImage else {
            symbols = []
            return
        }
        symbols = OutlineService.symbols(fileExtension: tab.file.fileExtension,
                                         content: tab.content)
    }
}
