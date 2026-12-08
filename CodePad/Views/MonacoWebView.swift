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
    /// Format Document (v1.4): token naik tiap kali user minta format
    /// (tombol / Cmd+Shift+F / Command Palette). Dikonsumsi sekali,
    /// pola yang sama seperti revealLine.
    var formatToken: Int = 0
    var onFormatConsumed: () -> Void = {}
    /// Hasil format dari JS: status ("ok" / "no-formatter" / "error" /
    /// "not-ready") + pesan error kalau ada.
    var onFormatResult: (String, String?) -> Void = { _, _ in }
    /// Go to Line (v1.5): token naik tiap kali user minta lompat ke
    /// baris `goToLineValue` (sheet Go to Line / Cmd+G). Pola token yang
    /// sama seperti formatToken — dikonsumsi sekali, guard `!= 0`.
    var goToLineToken: Int = 0
    var goToLineValue: Int = 1
    var onGoToLineConsumed: () -> Void = {}
    /// Garis hijau inline (v1.7, auto-apply AI): token naik tiap kali
    /// EditorView minta tandai / hapus decoration. `changedLines`
    /// kosong = hapus semua decoration; berisi nomor baris = tandai
    /// baris itu hijau. Pola token yang sama seperti formatToken.
    var changedLines: [Int] = []
    var changedLinesToken: Int = 0
    var onChangedLinesConsumed: () -> Void = {}
    /// Problems panel (v1.8): diagnostics Monaco (JS/TS/JSON/HTML/CSS)
    /// mengalir lewat postMessage "markersChanged" — diteruskan ke
    /// EditorView apa adanya (daftar kosong = tidak ada masalah).
    var onMarkersChange: ([ProblemItem]) -> Void = { _ in }
    /// Trigger Suggest (v1.8): token naik tiap kali Command Palette /
    /// menu minta popup IntelliSense muncul. Pola token yang sama
    /// seperti formatToken — dikonsumsi sekali, guard `!= 0`.
    var suggestToken: Int = 0
    var onSuggestConsumed: () -> Void = {}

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
        // Simpan dulu teks/bahasa terbaru — dipakai handler "ready" untuk
        // push pertama (BUG v1.3.1: sebelum fix ini, kalau updateUIView
        // jalan SEBELUM Monaco siap, guard di bawah return begitu saja
        // dan teks tidak pernah tersimpan di mana pun, jadi editor kosong
        // sampai tap kedua memicu updateUIView lagi).
        context.coordinator.pendingText = text
        context.coordinator.pendingLanguage = language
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
        // Format Document (v1.4): token naik = minta format sekali.
        // Guard `formatToken != 0` penting: onFormatConsumed mengembalikan
        // token ke 0, dan tanpa guard itu 0 akan dianggap token baru.
        if formatToken != 0 && formatToken != context.coordinator.lastFormatToken {
            context.coordinator.lastFormatToken = formatToken
            context.coordinator.formatDocument(webView: webView)
            DispatchQueue.main.async { onFormatConsumed() }
        }
        // Go to Line (v1.5): token naik = lompat sekali ke goToLineValue.
        // Guard yang sama seperti formatToken (token 0 = tidak ada request).
        if goToLineToken != 0 && goToLineToken != context.coordinator.lastGoToLineToken {
            context.coordinator.lastGoToLineToken = goToLineToken
            context.coordinator.goToLine(webView: webView, line: goToLineValue)
            DispatchQueue.main.async { onGoToLineConsumed() }
        }
        // Garis hijau inline (v1.7): token naik = tandai (lines berisi)
        // atau hapus (lines kosong) decoration hijau di Monaco.
        if changedLinesToken != 0 && changedLinesToken != context.coordinator.lastChangedLinesToken {
            context.coordinator.lastChangedLinesToken = changedLinesToken
            context.coordinator.markChangedLines(webView: webView, lines: changedLines)
            DispatchQueue.main.async { onChangedLinesConsumed() }
        }
        // Trigger Suggest (v1.8): token naik = paksa popup IntelliSense.
        if suggestToken != 0 && suggestToken != context.coordinator.lastSuggestToken {
            context.coordinator.lastSuggestToken = suggestToken
            context.coordinator.triggerSuggest(webView: webView)
            DispatchQueue.main.async { onSuggestConsumed() }
        }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: MonacoWebView
        var isReady = false
        /// Teks/bahasa terbaru dari updateUIView (juga saat belum ready) —
        /// di-push sekali saat bridge "ready" (fix bug tap-2x v1.3.1).
        var pendingText: String = ""
        var pendingLanguage: String = "plaintext"
        /// Referensi lemah ke WKWebView — dipakai untuk menerapkan
        /// EditorSettings tepat saat bridge "ready" (updateUIView belum
        /// tentu terpanggil lagi setelah itu).
        weak var webView: WKWebView?
        private var lastPushedText: String?
        private var lastLanguage: String?
        private var lastRevealedLine: Int?
        /// Format Document (v1.4): token terakhir yang sudah dijalankan.
        var lastFormatToken: Int = 0
        /// Go to Line (v1.5): token terakhir yang sudah dijalankan.
        var lastGoToLineToken: Int = 0
        /// Garis hijau inline (v1.7): token terakhir yang sudah dijalankan.
        var lastChangedLinesToken: Int = 0
        /// Trigger Suggest (v1.8): token terakhir yang sudah dijalankan.
        var lastSuggestToken: Int = 0
        /// Snapshot opsi editor terakhir yang dikirim ke JS; nil = belum
        /// pernah dikirim (paksa kirim pertama kali setelah ready).
        private var lastOptions: EditorOptions?

        /// Nilai EditorSettings yang diteruskan ke window.setEditorOptions.
        private struct EditorOptions: Equatable {
            var wordWrap: Bool
            var minimap: Bool
            var fontSize: Int
            var theme: String
            var intelliSense: Bool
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
                // Push isi file SEKARANG — updateUIView belum tentu
                // terpanggil lagi setelah ready (inilah bug "tap 2x":
                // updateUIView yang pertama lewat sebelum Monaco siap,
                // ready dulu cuma menerapkan EditorSettings, isi file
                // baru ke-push di updateUIView berikutnya).
                DispatchQueue.main.async {
                    if let webView = self.webView {
                        self.syncIfNeeded(webView: webView, text: self.pendingText, language: self.pendingLanguage)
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
            case "formatResult":
                // Format Document (v1.4): teruskan status ke EditorView.
                let status = dict["status"] as? String ?? "error"
                let message = dict["message"] as? String
                DispatchQueue.main.async { self.parent.onFormatResult(status, message) }
            case "markersChanged":
                // Problems panel (v1.8): diagnostics Monaco. Array dict
                // dari JS — field yang hilang = default aman (bukan crash).
                let raw = dict["problems"] as? [[String: Any]] ?? []
                let items: [ProblemItem] = raw.compactMap { d in
                    guard let message = d["message"] as? String, !message.isEmpty else { return nil }
                    return ProblemItem(
                        severity: d["severity"] as? String ?? "info",
                        message: message,
                        line: d["line"] as? Int ?? 1,
                        column: d["column"] as? Int ?? 1,
                        code: d["code"] as? String ?? ""
                    )
                }
                DispatchQueue.main.async { self.parent.onMarkersChange(items) }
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

        /// Format Document (v1.4): panggil window.formatDocument() di
        /// monaco.html. Hasilnya kembali lewat postMessage "formatResult"
        /// (ok / no-formatter / error / not-ready) — isi baru mengalir
        /// lewat contentChanged seperti ketikan biasa, jangan ditimpa.
        func formatDocument(webView: WKWebView) {
            webView.evaluateJavaScript("window.formatDocument();", completionHandler: nil)
        }

        /// Go to Line (v1.5): panggil window.goToLine(n) di monaco.html
        /// (clamp 1..lineCount + focus ada di sisi JS). Kursor baru
        /// mengalir balik lewat postMessage "cursor" seperti biasa.
        func goToLine(webView: WKWebView, line: Int) {
            webView.evaluateJavaScript("window.goToLine(\(line));", completionHandler: nil)
        }

        /// Garis hijau inline (v1.7): tandai baris yang ditambah AI
        /// (lines berisi) atau hapus semua decoration (lines kosong).
        /// Nomor baris dikirim sebagai array JSON — aman dari injeksi.
        func markChangedLines(webView: WKWebView, lines: [Int]) {
            let json = "[" + lines.map(String.init).joined(separator: ",") + "]"
            let js = lines.isEmpty
                ? "window.clearChangedLines();"
                : "window.markChangedLines(\(json));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        /// Called by AIAgentPanel "Apply ke editor" — inserts text at cursor.
        func insertText(webView: WKWebView, _ text: String) {
            let escaped = text
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "${", with: "\\${")
            webView.evaluateJavaScript("window.insertTextAtCursor(`\(escaped)`);", completionHandler: nil)
        }

        /// Trigger Suggest (v1.8): paksa popup IntelliSense di Monaco.
        func triggerSuggest(webView: WKWebView) {
            webView.evaluateJavaScript("window.triggerSuggest();", completionHandler: nil)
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
                theme: settings.themeId,
                intelliSense: settings.intelliSense
            )
            guard options != lastOptions else { return }
            lastOptions = options
            // themeId hanya berasal dari daftar supportedThemes (huruf,
            // angka, '-'), jadi aman disisipkan ke string JS.
            let js = "window.setEditorOptions({wordWrap: \(options.wordWrap), minimap: \(options.minimap), fontSize: \(options.fontSize), theme: '\(options.theme)', intelliSense: \(options.intelliSense)});"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}
