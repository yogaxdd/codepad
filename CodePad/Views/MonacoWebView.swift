import SwiftUI
import WebKit

/// WKWebView hosting Monaco Editor (the same editor engine VS Code uses),
/// loaded from monaco.html in the app bundle. Bridge:
///   Swift -> JS:  setValue(text), setLanguage(id), insertText(text), getValue()
///   JS -> Swift:  monacoBridge.postMessage({type:"contentChanged", value})
///                  monacoBridge.postMessage({type:"cursor", line, column})
///                  monacoBridge.postMessage({type:"ready"})
struct MonacoWebView: UIViewRepresentable {
    @Binding var text: String
    var language: String
    var onTextChange: (String) -> Void
    var onCursorChange: (Int, Int) -> Void
    /// Baris yang harus di-reveal (dari Code Search). Dikonsumsi sekali.
    var revealLine: Int? = nil
    var onRevealConsumed: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "monacoBridge")
        // Allow inline / CDN scripts used by monaco.html.
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.backgroundColor = UIColor(red: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255, alpha: 1)
        webView.isOpaque = false
        context.coordinator.webView = webView
        if let url = Bundle.main.url(forResource: "monaco", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Only push from Swift when the coordinator says the editor is ready
        // and the value actually differs (avoids clobbering typing).
        guard context.coordinator.isReady else { return }
        context.coordinator.syncIfNeeded(webView: webView, text: text, language: language)
        // v1.0: terapkan EditorSettings (wrap/minimap/font/tema) kalau berubah.
        context.coordinator.applyEditorOptions(webView: webView)
        // Code Search jump-to-line (v0.3): reveal sekali, lalu konsumsi.
        if let line = revealLine {
            context.coordinator.revealLine(webView: webView, line: line)
            DispatchQueue.main.async { onRevealConsumed() }
        }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: MonacoWebView
        var isReady = false
        /// Referensi lemah ke WKWebView — dipakai untuk menerapkan
        /// EditorSettings tepat saat bridge "ready" (updateUIView belum
        /// tentu terpanggil lagi setelah itu).
        weak var webView: WKWebView?
        private var lastPushedText: String?
        private var lastLanguage: String?
        private var lastRevealedLine: Int?
        /// Snapshot opsi editor terakhir yang dikirim ke JS; nil = belum
        /// pernah dikirim (paksa kirim pertama kali setelah ready).
        private var lastOptions: EditorOptions?

        /// Nilai EditorSettings yang diteruskan ke window.setEditorOptions.
        private struct EditorOptions: Equatable {
            var wordWrap: Bool
            var minimap: Bool
            var fontSize: Int
            var theme: String
        }

        init(parent: MonacoWebView) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }
            switch type {
            case "ready":
                isReady = true
                lastPushedText = nil
                lastOptions = nil
                // Terapkan setting tersimpan segera — updateUIView belum
                // tentu jalan lagi setelah ready.
                DispatchQueue.main.async {
                    if let webView = self.webView {
                        self.applyEditorOptions(webView: webView)
                    }
                }
            case "contentChanged":
                if let value = dict["value"] as? String {
                    lastPushedText = value
                    DispatchQueue.main.async { self.parent.onTextChange(value) }
                }
            case "cursor":
                let line = dict["line"] as? Int ?? 1
                let col = dict["column"] as? Int ?? 1
                DispatchQueue.main.async { self.parent.onCursorChange(line, col) }
            default: break
            }
        }

        func syncIfNeeded(webView: WKWebView, text: String, language: String) {
            if lastPushedText != text {
                lastPushedText = text
                let escaped = text
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "`", with: "\\`")
                    .replacingOccurrences(of: "${", with: "\\${")
                webView.evaluateJavaScript("window.setEditorValue(`\(escaped)`);", completionHandler: nil)
            }
            if lastLanguage != language {
                lastLanguage = language
                webView.evaluateJavaScript("window.setEditorLanguage('\(language)');", completionHandler: nil)
            }
        }

        /// Code Search jump-to-line (v0.3): scroll ke baris + pindah cursor.
        /// lastRevealedLine mencegah reveal berulang sebelum Swift
        /// mengonsumsi permintaan (updateUIView bisa terpanggil berkali-kali).
        func revealLine(webView: WKWebView, line: Int) {
            guard lastRevealedLine != line else { return }
            lastRevealedLine = line
            webView.evaluateJavaScript("window.revealLine(\(line));", completionHandler: nil)
        }

        /// Called by AIAgentPanel "Apply ke editor" — inserts text at cursor.
        func insertText(webView: WKWebView, _ text: String) {
            let escaped = text
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "${", with: "\\${")
            webView.evaluateJavaScript("window.insertTextAtCursor(`\(escaped)`);", completionHandler: nil)
        }

        /// v1.0 (A2): kirim EditorSettings ke monaco.html — HANYA kalau ada
        /// nilai yang berubah dari kiriman terakhir (lastOptions). Dipanggil
        /// dari updateUIView dan sekali saat bridge "ready".
        func applyEditorOptions(webView: WKWebView) {
            let settings = EditorSettings.shared
            let options = EditorOptions(
                wordWrap: settings.wordWrap,
                minimap: settings.showMinimap,
                fontSize: settings.fontSize,
                theme: settings.themeId
            )
            guard options != lastOptions else { return }
            lastOptions = options
            // themeId hanya berasal dari daftar supportedThemes (huruf,
            // angka, '-'), jadi aman disisipkan ke string JS.
            let js = "window.setEditorOptions({wordWrap: \(options.wordWrap), minimap: \(options.minimap), fontSize: \(options.fontSize), theme: '\(options.theme)'});"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}
