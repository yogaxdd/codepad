import SwiftUI
import WebKit

/// Panel Markdown Preview (v1.4) — panel kanan ala Live Preview, tapi
/// untuk file .md/.markdown: markdown-preview.html di bundle me-render
/// isi file lewat marked.js (CDN jsDelivr, v15.0.12 — butuh internet).
/// Auto-update saat file disimpan (FileStore.lastSavedAt, tercakup
/// auto-save 1 detik) dan saat ganti tab. Kalau marked.js gagal load
/// (offline), halaman menampilkan pesan jelas, bukan halaman kosong.
struct MarkdownPreviewView: View {
    @EnvironmentObject private var fileStore: FileStore
    @State private var renderToken = 0
    @State private var markedAvailable: Bool?

    private var isMarkdownTab: Bool {
        guard let tab = fileStore.activeTab, !tab.isImage else { return false }
        return tab.file.fileExtension == "md" || tab.file.fileExtension == "markdown"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar preview
            HStack(spacing: 8) {
                Image(systemName: "eye")
                    .foregroundColor(isMarkdownTab ? .green : Color(white: 0.6))
                Text(isMarkdownTab ? "Preview — \(fileStore.activeTab?.title ?? "")" : "Markdown Preview")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                if isMarkdownTab {
                    Button { renderToken += 1 } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12))
                    }
                    .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                    .help("Refresh preview")
                }
                Button { NotificationCenter.default.post(name: .toggleMarkdownPreview, object: nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 11))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.6))
                .help("Tutup preview")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(hex: 0x252526))
            Divider().background(Color(white: 0.15))

            if isMarkdownTab, let tab = fileStore.activeTab {
                MarkdownPreviewWebView(
                    markdown: tab.content,
                    renderToken: renderToken,
                    onMarkedAvailable: { markedAvailable = $0 }
                )
                .background(Color(hex: 0x1E1E1E))
                if markedAvailable == false {
                    Text("marked.js gagal dimuat — preview butuh internet (CDN jsDelivr). Periksa koneksi, lalu pencet Refresh.")
                        .font(.system(size: 11)).foregroundColor(.orange)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0x2D2D2D))
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "eye")
                        .font(.system(size: 40)).foregroundColor(Color(white: 0.3))
                    Text("Buka file .md untuk preview")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                    Text("Preview menampilkan hasil render Markdown dari file yang sedang aktif — update otomatis setiap kali file disimpan.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0x1E1E1E))
                .padding()
            }
        }
        .frame(minWidth: 320, idealWidth: 480, maxWidth: 640)
        .background(Color(hex: 0x252526))
        // Simpan (auto-save 1 detik tercakup) → render ulang, tapi hanya
        // kalau file yang disimpan adalah file .md yang sedang di-preview.
        .onChange(of: fileStore.lastSavedAt) { _, _ in
            guard isMarkdownTab, let saved = fileStore.lastSavedURL,
                  saved == fileStore.activeTab?.file.url else { return }
            renderToken += 1
        }
        // Ganti tab .md lain → preview ikut pindah file.
        .onChange(of: fileStore.activeTabID) { _, _ in renderToken += 1 }
    }
}

/// WKWebView khusus Markdown Preview. Teks dikirim base64 (aman untuk
/// unicode — pola yang sama seperti LocalPythonRunner), di-render oleh
/// marked.js di markdown-preview.html.
private struct MarkdownPreviewWebView: UIViewRepresentable {
    let markdown: String
    let renderToken: Int
    var onMarkedAvailable: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "mdBridge")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.backgroundColor = UIColor(red: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255, alpha: 1)
        webView.isOpaque = false
        context.coordinator.webView = webView
        context.coordinator.pendingMarkdown = markdown
        if let url = Bundle.main.url(forResource: "markdown-preview", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Simpan dulu (dipakai handler "ready" — pola fix tap-2x v1.3.1).
        context.coordinator.pendingMarkdown = markdown
        guard context.coordinator.isReady else { return }
        context.coordinator.renderIfNeeded(webView: webView, markdown: markdown, token: renderToken)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: MarkdownPreviewWebView
        var isReady = false
        var pendingMarkdown: String = ""
        weak var webView: WKWebView?
        private var lastRenderedMarkdown: String?
        private var lastToken: Int?

        // MarkdownPreviewWebView adalah struct file-scope (private),
        // BUKAN nested type MarkdownPreviewView — path bertitik di sini
        // yang bikin build v1.4 gagal ("not a member type").
        init(parent: MarkdownPreviewWebView) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }
            switch type {
            case "ready":
                isReady = true
                lastRenderedMarkdown = nil
                lastToken = nil
                let available = dict["markedAvailable"] as? Bool ?? false
                DispatchQueue.main.async {
                    self.parent.onMarkedAvailable(available)
                    if let webView = self.webView {
                        self.renderIfNeeded(webView: webView, markdown: self.pendingMarkdown, token: 0)
                    }
                }
            case "rendered":
                break
            default: break
            }
        }

        func renderIfNeeded(webView: WKWebView, markdown: String, token: Int) {
            // Render ulang kalau isi berubah ATAU tombol Refresh ditekan
            // (token berubah). Token 0 dari handler ready = render pertama.
            guard lastRenderedMarkdown != markdown || lastToken != token else { return }
            lastRenderedMarkdown = markdown
            lastToken = token
            let b64 = Data(markdown.utf8).base64EncodedString()
            webView.evaluateJavaScript("window.renderMarkdown('\(b64)');", completionHandler: nil)
        }
    }
}

extension Notification.Name {
    /// Toggle panel Markdown Preview (ContentView). Didefinisikan sekali
    /// di sini — jangan didefinisikan ulang di file lain.
    static let toggleMarkdownPreview = Notification.Name("CodePad.toggleMarkdownPreview")
}
