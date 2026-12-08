import SwiftUI
import AVKit

/// v1.8: preview video (MP4/MOV/M4V) — dibuka dari Explorer, sama
/// seperti preview gambar v0.3.1: video ditampilkan apa adanya, tidak
/// bisa diedit, dan tidak pernah disimpan ulang (jadi file asli aman).
/// WebM sengaja TIDAK masuk — AVPlayer iOS tidak bisa memutar WebM;
/// file .webm tetap dibuka sebagai teks/biner seperti sebelumnya.
/// Tab video: content kosong, saveTab menolak (sama seperti tab gambar).
struct VideoPreviewView: View {
    let tab: EditorTab
    @ObservedObject private var editorSettings = EditorSettings.shared
    @State private var player: AVPlayer?
    @State private var durationText: String?
    @State private var loadError: String?

    var body: some View {
        VStack(spacing: 0) {
            // Header info: nama + durasi + ukuran file.
            HStack(spacing: 8) {
                Image(systemName: "film").font(.system(size: 12)).foregroundColor(.purple)
                Text(tab.title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                if let durationText {
                    Text(durationText)
                        .font(.system(size: 11)).foregroundColor(Color(white: 0.6))
                }
                Text(formattedSize(tab.fileSize))
                    .font(.system(size: 11)).foregroundColor(Color(white: 0.6))
                Spacer()
                Text("Preview — tidak bisa diedit").font(.system(size: 11)).foregroundColor(Color(white: 0.5))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(editorSettings.uiTheme.sidebarBackground)
            Divider().background(Color(white: 0.15))

            if let player {
                VideoPlayer(player: player)
                    .background(Color.black)
            } else if let err = loadError {
                VStack(spacing: 8) {
                    Image(systemName: "film.slash").font(.system(size: 32)).foregroundColor(Color(white: 0.4))
                    Text(err).font(.system(size: 13)).foregroundColor(.red).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(editorSettings.uiTheme.editorBackground)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(editorSettings.uiTheme.editorBackground)
            }
        }
        .task(id: tab.id) {
            // Cek file ada + tidak kosong dulu (iCloud belum
            // ter-download / file rusak) sebelum membuat player — kalau
            // tidak, VideoPlayer tampil hitam tanpa penjelasan.
            let size = (try? FileManager.default.attributesOfItem(atPath: tab.file.url.path)[.size] as? Int64) ?? 0
            guard size > 0 else {
                loadError = "Tidak bisa membaca video \(tab.title) (file kosong / belum ter-download dari iCloud)."
                return
            }
            let asset = AVURLAsset(url: tab.file.url)
            let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            player = newPlayer
            newPlayer.play()
            // Durasi: muat async (bisa lambat untuk file besar / iCloud).
            if let duration = try? await asset.load(.duration), duration.isNumeric {
                let seconds = CMTimeGetSeconds(duration)
                if seconds.isFinite, seconds > 0 {
                    durationText = formattedDuration(seconds)
                }
            }
        }
        .onDisappear {
            // Berhenti memutar saat tab diganti / ditutup.
            player?.pause()
            player = nil
        }
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", minutes, secs)
    }

    private func formattedSize(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }
}
