import Foundation
import WebKit
import Combine

/// Runner Python lokal (v1.3) — Pyodide, yaitu CPython yang di-compile ke
/// WebAssembly dan jalan di dalam WKWebView tersembunyi (pyodide.html di
/// bundle, runtime di-load dari CDN jsDelivr v0.26.4).
///
/// Jujur di UI + README: ini Python BENERAN (print, loop, fungsi, import
/// modul stdlib murni Python), tapi BUKAN CPython native — butuh internet
/// saat pertama load (download runtime, lalu di-cache), load pertama
/// lambat, tidak bisa pip install package native, tidak bisa akses file
/// iPad (tidak ada open()/input() ke file lokal; `input()` juga tidak
/// didukung Pyodide di WebView dan akan error).
///
/// WKWebView disimpan di singleton (strong ref) supaya Pyodide tidak
/// di-load ulang setiap kali panel terminal dibuka-tutup; TerminalPanel
/// juga me-mount web view ini sebagai view 1x1 tak terlihat supaya ia
/// tetap berada di hierarchy saat panel terbuka. Apakah web view yang
/// tidak di hierarchy tetap jalan saat panel ditutup BELUM terverifikasi
/// di iPad fisik — kalau ternyata pause, load ulang terjadi saat panel
/// dibuka lagi (runtime sudah di-cache, jadi lebih cepat).
final class LocalPythonRunner: NSObject, ObservableObject, WKScriptMessageHandler {
    static let shared = LocalPythonRunner()

    enum LoadState: Equatable {
        case idle
        case loading
        case ready(pythonVersion: String)
        case failed(String)

        var displayText: String {
            switch self {
            case .idle: return "Pyodide: belum dimuat"
            case .loading: return "Pyodide: Memuat… (pertama kali agak lama, butuh internet)"
            case .ready(let v): return "Pyodide: Siap — Python \(v)"
            case .failed(let m): return "Pyodide: Gagal — \(m)"
            }
        }
    }

    @Published private(set) var state: LoadState = .idle

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    /// Web view Pyodide — dibuat sekali, dipertahankan singleton.
    /// TerminalPanel me-mount ini sebagai view 1x1 tak terlihat.
    private(set) var webView: WKWebView?

    private var currentRunId: String?
    private var currentCompletion: (([LocalJSRunner.LogLine]) -> Void)?
    private var currentLines: [LocalJSRunner.LogLine] = []
    private var timeoutWorkItem: DispatchWorkItem?
    /// Satu run yang menunggu Pyodide siap (jangan hilang kalau user
    /// Run saat loading — jalankan otomatis begitu ready).
    private var pendingRun: (code: String, completion: ([LocalJSRunner.LogLine]) -> Void)?

    private override init() { super.init() }

    /// Buat + load web view (main thread — WKWebView wajib main thread).
    /// Idempotent: kalau sudah dibuat, tidak buat lagi.
    func ensureLoaded() {
        if Thread.isMainThread {
            ensureLoadedOnMain()
        } else {
            DispatchQueue.main.async { [weak self] in self?.ensureLoadedOnMain() }
        }
    }

    private func ensureLoadedOnMain() {
        guard webView == nil else { return }
        state = .loading
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "pyodideBridge")
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .clear
        // scrollView tidak perlu disentuh — view 1x1 tak terlihat.
        webView = view
        guard let url = Bundle.main.url(forResource: "pyodide", withExtension: "html") else {
            state = .failed("pyodide.html tidak ada di bundle app.")
            return
        }
        view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    /// Coba load ulang setelah gagal (buat web view baru).
    func retryLoad() {
        timeoutWorkItem?.cancel()
        currentRunId = nil
        currentCompletion = nil
        currentLines = []
        webView = nil
        state = .idle
        ensureLoaded()
    }

    /// Jalankan kode Python. Kalau Pyodide belum siap, run di-queue (satu
    /// pending) dan jalan otomatis begitu ready. Completion selalu di
    /// main thread. Timeout 30 detik per run.
    func run(code: String, completion: @escaping ([LocalJSRunner.LogLine]) -> Void) {
        let execute: () -> Void = { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { self.startRun(code: code, completion: completion) }
        }
        switch state {
        case .ready:
            execute()
        case .failed(let message):
            completion([LocalJSRunner.LogLine(
                kind: .stderr,
                text: "Pyodide gagal dimuat: \(message). Periksa internet, lalu ganti mode terminal dan kembali lagi untuk retry.")])
        case .idle, .loading:
            // Queue satu run pending (run baru menggantikan yang lama
            // supaya tidak menumpuk kalau user menekan Run berkali-kali
            // saat loading).
            pendingRun = (code: code, completion: completion)
            ensureLoaded()
        }
    }

    // MARK: - Run

    private func startRun(code: String, completion: @escaping ([LocalJSRunner.LogLine]) -> Void) {
        guard let webView else {
            completion([LocalJSRunner.LogLine(kind: .stderr, text: "Web view Pyodide belum dibuat.")])
            return
        }
        let runId = UUID().uuidString
        currentRunId = runId
        currentCompletion = completion
        currentLines = []
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.currentRunId == runId else { return }
            self.currentLines.append(LocalJSRunner.LogLine(
                kind: .stderr,
                text: "Timeout 30 detik — mungkin infinite loop. Pyodide di WebView tidak bisa di-interrupt; ganti mode terminal lalu kembali untuk me-reset."))
            self.finishRun()
        }
        timeoutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: item)
        let b64 = Data(code.utf8).base64EncodedString()
        webView.evaluateJavaScript("window.runPython('\(b64)', '\(runId)');", completionHandler: nil)
    }

    private func finishRun() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        currentRunId = nil
        let completion = currentCompletion
        let lines = currentLines
        currentCompletion = nil
        currentLines = []
        completion?(lines)
    }

    // MARK: - WKScriptMessageHandler (pyodide.html -> Swift)

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else { return }
        switch type {
        case "ready":
            let version = dict["pythonVersion"] as? String ?? "0.26.4"
            state = .ready(pythonVersion: version)
            if let pending = pendingRun {
                pendingRun = nil
                startRun(code: pending.code, completion: pending.completion)
            }
        case "loadError":
            let text = dict["text"] as? String ?? "unknown error"
            state = .failed(text)
            if let pending = pendingRun {
                pendingRun = nil
                pending.completion([LocalJSRunner.LogLine(
                    kind: .stderr,
                    text: "Pyodide gagal dimuat: \(text). Periksa internet lalu retry.")])
            }
        case "output":
            // Abaikan output dari run yang sudah selesai (telat setelah timeout).
            guard let runId = dict["runId"] as? String, runId == currentRunId,
                  let text = dict["text"] as? String else { return }
            let stream = dict["stream"] as? String ?? "stdout"
            currentLines.append(LocalJSRunner.LogLine(
                kind: stream == "stderr" ? .stderr : .stdout, text: text))
        case "error":
            guard let runId = dict["runId"] as? String, runId == currentRunId,
                  let text = dict["text"] as? String else { return }
            currentLines.append(LocalJSRunner.LogLine(kind: .stderr, text: text))
        case "done":
            guard let runId = dict["runId"] as? String, runId == currentRunId else { return }
            finishRun()
        default:
            break
        }
    }
}
