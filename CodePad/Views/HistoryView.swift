import SwiftUI

/// Panel Riwayat File (v1.4) — menutup lubang v0.4: Accept Diff dan
/// Apply AI dulu tidak bisa di-undo. FileStore menyimpan snapshot isi
/// file SEBELUM Diff Accept / Apply AI (di memori saja, maks 10 per file,
/// maks 100KB per snapshot — hilang saat app ditutup, dicatat di README).
/// Tap "Pulihkan" → isi file diganti snapshot; snapshot saat ini ikut
/// tersimpan dulu sebagai "Sebelum pulihkan" supaya tidak hilang.
struct HistoryView: View {
    @EnvironmentObject private var fileStore: FileStore
    @Environment(\.dismiss) private var dismiss

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM HH:mm:ss"
        f.locale = Locale(identifier: "id_ID")
        return f
    }()

    private var snapshots: [FileStore.FileSnapshot] {
        guard let tab = fileStore.activeTab else { return [] }
        return fileStore.snapshots(for: tab.file.url)
    }

    var body: some View {
        NavigationView {
            Group {
                if fileStore.activeTab == nil {
                    VStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                        Text("Buka file dulu untuk melihat riwayatnya.")
                            .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if snapshots.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                        Text("Belum ada riwayat untuk \(fileStore.activeTab?.title ?? "").")
                            .font(.system(size: 13)).foregroundColor(Color(white: 0.6))
                            .multilineTextAlignment(.center)
                        Text("Snapshot dibuat otomatis sebelum Diff Accept dan Apply AI — jadi perubahan AI selalu bisa dikembalikan.")
                            .font(.system(size: 11)).foregroundColor(Color(white: 0.45))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(snapshots) { snap in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(snap.source)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text("\(Self.timeFormatter.string(from: snap.date)) · \(snap.content.count) karakter")
                                        .font(.system(size: 11))
                                        .foregroundColor(Color(white: 0.55))
                                }
                                Spacer()
                                Button("Pulihkan") {
                                    fileStore.restoreSnapshot(snap)
                                    dismiss()
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.green)
                                .buttonStyle(.plain)
                            }
                            .listRowBackground(Color(hex: 0x252526))
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(Color(hex: 0x1E1E1E))
            .navigationTitle("Riwayat — \(fileStore.activeTab?.title ?? "File")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

extension Notification.Name {
    /// Buka sheet Riwayat File (ContentView). Didefinisikan sekali di sini.
    static let showFileHistory = Notification.Name("CodePad.showFileHistory")
}
