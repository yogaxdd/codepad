import SwiftUI
import WebKit

/// Panel preview Live Server (v1.1) — panel kanan ala VS Code, bukan sheet:
/// editor di kiri, halaman HTML yang sedang di-serve di kanan.
/// WKWebView me-load `http://localhost:<port>/<path file HTML aktif>`.
/// Reload otomatis saat file disimpan (lihat FileStore.lastSavedAt).
struct LivePreviewView: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var liveServer: LiveServer
    @State private var reloadToken = 0
    @State private var addressText = ""
    @State private var copied = false

    /// URL preview untuk tab aktif: file HTML relatif ke root server.
    /// File HTML di luar root server → root server diganti ke folder
    /// induk file itu saat Go Live ditekan (lihat ContentView.goLive()).
    private var previewURL: URL? {
        guard liveServer.isRunning,
              let tab = fileStore.activeTab, !tab.isImage,
              tab.file.fileExtension == "html" || tab.file.fileExtension == "htm",
              let root = liveServer.rootURL,
              let relative = liveServer.relativePath(for: tab.file.url, root: root) else {
            return liveServer.url
        }
        let encoded = relative.split(separator: "/")
            .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
        return URL(string: "http://localhost:\(liveServer.port)/\(encoded)")
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar preview
            HStack(spacing: 8) {
                Image(systemName: "play.circle.fill")
                    .foregroundColor(liveServer.isRunning ? .green : Color(white: 0.6))
                Text(liveServer.isRunning ? "Live :\(liveServer.port)" : "Live Server mati")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                if liveServer.isRunning {
                    Button { reloadToken += 1 } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12))
                    }
                    .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                    .help("Refresh preview")
                    Button { openInSafari() } label: {
                        Image(systemName: "safari").font(.system(size: 12))
                    }
                    .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                    .help("Buka di Safari")
                    Button { NotificationCenter.default.post(name: .stopLiveServer, object: nil) } label: {
                        Image(systemName: "stop.circle").font(.system(size: 12))
                    }
                    .buttonStyle(.plain).foregroundColor(.red)
                    .help("Stop Live Server")
                }
                Button { NotificationCenter.default.post(name: .toggleLivePreview, object: nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 11))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.6))
                .help("Tutup preview")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(hex: 0x252526))
            Divider().background(Color(white: 0.15))

            // Address bar (tap = copy URL)
            if liveServer.isRunning, let url = previewURL {
                Button {
                    UIPasteboard.general.string = url.absoluteString
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "link").font(.system(size: 11)).foregroundColor(Color(white: 0.6))
                        Text(copied ? "Disalin: \(url.absoluteString)" : url.absoluteString)
                            .font(.system(size: 11)).foregroundColor(Color(white: 0.75))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .background(Color(hex: 0x2D2D2D))
                Divider().background(Color(white: 0.15))
            }

            // WebView / placeholder
            if liveServer.isRunning, let url = previewURL {
                LivePreviewWebView(url: url, reloadToken: reloadToken)
                    .background(Color(hex: 0x1E1E1E))
            } else if !liveServer.isRunning {
                VStack(spacing: 12) {
                    Image(systemName: "play.circle")
                        .font(.system(size: 40)).foregroundColor(Color(white: 0.3))
                    Text("Live Server belum jalan")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Buka file .html, lalu pencet tombol Go Live di tab bar editor.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                        .multilineTextAlignment(.center)
                    Button("Go Live") {
                        NotificationCenter.default.post(name: .goLive, object: nil)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color.green.opacity(0.2))
                    .foregroundColor(.green)
                    .cornerRadius(8)
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1E1E1E))
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 40)).foregroundColor(Color(white: 0.3))
                    Text("Buka file .html untuk preview")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Server jalan di \(liveServer.urlString ?? ""), tapi tab aktif bukan file HTML — preview menampilkan listing folder.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1E1E1E))
            }
        }
        .frame(minWidth: 320, idealWidth: 480, maxWidth: 640)
        .background(Color(hex: 0x252526))
        // Live reload: file disimpan → reload preview kalau file yang
        // disimpan relevan (file HTML yang di-preview, atau css/js/img
        // di bawah root server — browser me-load ulang dari server).
        .onChange(of: fileStore.lastSavedAt) { _, _ in
            guard liveServer.isRunning, let saved = fileStore.lastSavedURL,
                  let root = liveServer.rootURL else { return }
            let path = saved.standardizedFileURL.path
            guard path.hasPrefix(root.standardizedFileURL.path + "/") else { return }
            reloadToken += 1
        }
        // Ganti tab HTML lain → preview ikut pindah file.
        .onChange(of: fileStore.activeTabID) { _, _ in reloadToken += 1 }
        .onAppear { addressText = previewURL?.absoluteString ?? "" }
    }

    private func openInSafari() {
        guard let url = previewURL else { return }
        UIApplication.shared.open(url)
    }
}

/// WKWebView khusus preview. Beda dengan MonacoWebView: ini me-load URL
/// http, bukan file lokal. Reload dipicu perubahan `reloadToken`.
private struct LivePreviewWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.backgroundColor = .white
        webView.isOpaque = true
        context.coordinator.webView = webView
        context.coordinator.lastURL = url
        context.coordinator.lastToken = reloadToken
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // URL berubah (ganti file HTML) atau token reload berubah
        // (file disimpan) → load ulang, tanpa cache.
        if context.coordinator.lastURL != url || context.coordinator.lastToken != reloadToken {
            context.coordinator.lastURL = url
            context.coordinator.lastToken = reloadToken
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData))
        }
    }

    final class Coordinator: NSObject {
        weak var webView: WKWebView?
        var lastURL: URL?
        var lastToken: Int = 0
    }
}
