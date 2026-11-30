import Foundation
import Network
import Combine

/// Live Server lokal (v1.1) — server HTTP statis di perangkat sendiri,
/// seperti "Go Live" di VS Code. BUKAN hosting publik, BUKAN Node/PHP:
/// hanya melayani file statis (HTML/CSS/JS client-side, gambar, dll)
/// dari folder yang sedang dibuka, lewat `http://localhost:<port>/`.
///
/// Implementasi: Network framework (`NWListener`, TCP). Satu koneksi =
/// satu request HTTP/1.1 sederhana: baca header sampai `\r\n\r\n`,
/// kirim `Content-Type` + `Content-Length` + body, lalu tutup koneksi
/// (`Connection: close`). Jalan di background queue, bukan main thread.
final class LiveServer: ObservableObject {
    @Published var isRunning = false
    @Published var port: UInt16 = 8080
    @Published var urlString: String?
    @Published var errorText: String?

    /// Folder yang sedang di-serve (rootURL FileStore, atau folder induk
    /// file single yang di luar root).
    private(set) var rootURL: URL?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "codepad.liveserver", qos: .userInitiated)
    private var triedPorts: [UInt16] = []
    private let candidatePorts: [UInt16] = [8080, 8081, 8082, 8083, 8084, 8085]

    var url: URL? {
        guard isRunning else { return nil }
        return URL(string: "http://localhost:\(port)/")
    }

    deinit { stop() }

    /// Start server. Idempotent: kalau sudah jalan di root yang sama,
    /// tidak ngapa-ngapain. Kalau root berubah, restart di root baru.
    func start(root: URL) {
        if isRunning, rootURL?.standardizedFileURL.path == root.standardizedFileURL.path {
            return
        }
        stop()
        rootURL = root
        errorText = nil
        triedPorts = []
        tryNextPort()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        urlString = nil
    }

    // MARK: - Port fallback

    private func tryNextPort() {
        guard let root = rootURL else { return }
        let remaining = candidatePorts.filter { !triedPorts.contains($0) }
        guard let next = remaining.first else {
            DispatchQueue.main.async { [weak self] in
                self?.errorText = "Live Server gagal start: port 8080–8085 semuanya terpakai."
            }
            return
        }
        triedPorts.append(next)
        startListener(on: next, root: root)
    }

    private func startListener(on port: UInt16, root: URL) {
        let parameters = NWParameters.tcp
        // NWListener dengan port eksplisit; init-nya throwing di SDK ini
        // (build v1.1 gagal "call can throw" tanpa try) — gagal di sini
        // langsung coba port berikutnya.
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.errorText = "Port \(port) gagal (\(error.localizedDescription)) — mencoba port lain…"
            }
            tryNextPort()
            return
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                DispatchQueue.main.async {
                    self.port = port
                    self.isRunning = true
                    self.urlString = "http://localhost:\(port)"
                    self.errorText = nil
                }
            case .failed(let error):
                // Port terpakai / tidak bisa bind — coba port berikutnya.
                // Hanya lanjut kalau listener ini masih yang aktif.
                if self.listener === listener {
                    self.listener = nil
                    DispatchQueue.main.async {
                        self.errorText = "Port \(port) gagal (\(error.localizedDescription)) — mencoba port lain…"
                    }
                    self.tryNextPort()
                }
            case .cancelled:
                break
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection, root: root)
        }
        listener.start(queue: queue)
    }

    // MARK: - Satu koneksi = satu request

    private func handleConnection(_ connection: NWConnection, root: URL) {
        connection.start(queue: queue)
        // Baca header request (maks 8 KB — cukup untuk GET biasa).
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            defer { connection.cancel() }
            guard error == nil, let data, !data.isEmpty,
                  let request = String(data: data, encoding: .utf8) else { return }
            let response = self.response(for: request, root: root)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
            _ = isComplete
        }
    }

    // MARK: - Routing

    /// Parse request line `GET /path?query HTTP/1.1`, map ke file di root.
    /// Path traversal (`..`) ditolak — file hasil resolve harus tetap
    /// berada di bawah root.
    func response(for request: String, root: URL) -> Data {
        let firstLine = request.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else {
            return httpResponse(status: 405, reason: "Method Not Allowed",
                                contentType: "text/plain; charset=utf-8",
                                body: Data("Hanya GET yang didukung.".utf8))
        }
        var rawPath = String(parts[1])
        if let q = rawPath.firstIndex(of: "?") { rawPath = String(rawPath[..<q]) }
        if let q = rawPath.firstIndex(of: "#") { rawPath = String(rawPath[..<q]) }
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        var relative = decoded
        while relative.hasPrefix("/") { relative.removeFirst() }

        let rootPath = root.standardizedFileURL.path
        var target = root.appendingPathComponent(relative)
        // Normalisasi ".." lalu cek tetap di bawah root.
        target = URL(fileURLWithPath: target.standardizedFileURL.path)
        guard target.path == rootPath || target.path.hasPrefix(rootPath + "/") else {
            return httpResponse(status: 403, reason: "Forbidden",
                                contentType: "text/plain; charset=utf-8",
                                body: Data("Akses di luar folder proyek ditolak.".utf8))
        }

        var isDir: ObjCBool = false
        let fm = FileManager.default
        guard fm.fileExists(atPath: target.path, isDirectory: &isDir) else {
            return notFound(path: decoded)
        }
        if isDir.boolValue {
            // Cari index.html / index.htm di folder itu.
            for indexName in ["index.html", "index.htm"] {
                let index = target.appendingPathComponent(indexName)
                if fm.fileExists(atPath: index.path) {
                    return serveFile(at: index)
                }
            }
            return directoryListing(for: target, requestPath: decoded, root: root)
        }
        return serveFile(at: target)
    }

    private func serveFile(at url: URL) -> Data {
        guard let data = try? Data(contentsOf: url) else {
            return httpResponse(status: 500, reason: "Internal Server Error",
                                contentType: "text/plain; charset=utf-8",
                                body: Data("Tidak bisa membaca file.".utf8))
        }
        return httpResponse(status: 200, reason: "OK",
                            contentType: mimeType(for: url.pathExtension.lowercased()),
                            body: data)
    }

    private func notFound(path: String) -> Data {
        let body = """
        <!doctype html><meta charset="utf-8"><title>404 — CodePad Live Server</title>
        <body style="font-family:-apple-system,sans-serif;background:#1e1e1e;color:#fff;padding:24px">
        <h1>404 — tidak ditemukan</h1><p>\(htmlEscaped(path))</p>
        <p><a style="color:#4da3ff" href="/">← kembali ke /</a></p></body>
        """
        return httpResponse(status: 404, reason: "Not Found",
                            contentType: "text/html; charset=utf-8",
                            body: Data(body.utf8))
    }

    /// Listing folder sederhana (kalau tidak ada index.html): link ke
    /// tiap file/subfolder, diurutkan folder dulu lalu nama.
    private func directoryListing(for dir: URL, requestPath: String, root: URL) -> Data {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let sorted = items.sorted {
            let aDir = (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let bDir = (try? $1.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if aDir != bDir { return aDir && !bDir }
            return $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased()
        }
        var rows = ""
        let base = requestPath.hasSuffix("/") ? requestPath : requestPath + "/"
        if base != "/" {
            rows += "<li><a href=\"../\">../</a></li>"
        }
        for item in sorted {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let name = item.lastPathComponent + (isDir ? "/" : "")
            let href = base + (name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)
            rows += "<li><a href=\"\(htmlEscaped(href))\">\(htmlEscaped(name))</a></li>"
        }
        let body = """
        <!doctype html><meta charset="utf-8"><title>Index of \(htmlEscaped(requestPath)) — CodePad Live Server</title>
        <body style="font-family:-apple-system,sans-serif;background:#1e1e1e;color:#fff;padding:24px">
        <h1>Index of \(htmlEscaped(requestPath))</h1><ul>\(rows)</ul>
        <p style="color:#888">CodePad Live Server — file statis saja.</p></body>
        """
        return httpResponse(status: 200, reason: "OK",
                            contentType: "text/html; charset=utf-8",
                            body: Data(body.utf8))
    }

    private func httpResponse(status: Int, reason: String, contentType: String, body: Data) -> Data {
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        // no-cache: penting untuk live reload — browser tidak boleh
        // menyajikan HTML/CSS lama dari cache setelah file disimpan.
        head += "Cache-Control: no-cache, no-store, must-revalidate\r\n"
        head += "Connection: close\r\n\r\n"
        var result = Data(head.utf8)
        result.append(body)
        return result
    }

    private func htmlEscaped(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// MIME type untuk file yang di-serve. .php/.py/.rb TIDAK dieksekusi
    /// — hanya dikirim sebagai text/plain (lihat batasan di README).
    func mimeType(for ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "xml": return "application/xml; charset=utf-8"
        case "txt", "md": return "text/plain; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "mp3": return "audio/mpeg"
        case "mp4": return "video/mp4"
        case "wasm": return "application/wasm"
        default: return "application/octet-stream"
        }
    }

    /// Path file relatif ke root yang sedang di-serve (nil kalau di luar root).
    func relativePath(for fileURL: URL, root: URL? = nil) -> String? {
        let base = (root ?? rootURL)?.standardizedFileURL.path ?? ""
        let path = fileURL.standardizedFileURL.path
        guard !base.isEmpty, path.hasPrefix(base + "/") else { return nil }
        return String(path.dropFirst(base.count + 1))
    }
}

/// Notification names untuk Live Server (didefinisikan sekali, di sini).
extension Notification.Name {
    /// Toggle panel preview Live Server (ContentView).
    static let toggleLivePreview = Notification.Name("CodePad.toggleLivePreview")
    /// Start server + buka preview (ContentView, Command Palette, App menu).
    static let goLive = Notification.Name("CodePad.goLive")
    /// Stop server (Command Palette, preview toolbar).
    static let stopLiveServer = Notification.Name("CodePad.stopLiveServer")
}
