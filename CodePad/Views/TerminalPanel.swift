import SwiftUI
import WebKit

/// Terminal panel (v1.2, 3 mode di v1.3) — panel bawah ala VS Code, BUKAN placeholder lagi.
/// Tiga mode (jujur di UI + README):
/// - Lokal (JS): JavaScript murni via JavaScriptCore + Node-shim v1.3 — tanpa npm/require.
/// - Lokal (Python): Python beneran via Pyodide (WASM) di iPad — tanpa VPS.
/// - Remote (VPS): perintah + file .js/.py dikirim ke codepad-runner di
///   VPS/laptop (Node/Python beneran), output kembali ke panel ini.
/// Panel dibuka dari StatusBar / Command Palette / menu Run, dan otomatis
/// terbuka saat tombol ▶ Run ditekan untuk file aktif.
struct TerminalPanel: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var terminalSettings = TerminalSettings.shared
    @ObservedObject private var editorSettings = EditorSettings.shared
    /// v1.3: Pyodide — diamati supaya status load tampil di header.
    @ObservedObject private var pythonRunner = LocalPythonRunner.shared

    private struct Line: Identifiable {
        let id = UUID()
        let kind: Kind
        let text: String
        enum Kind { case input, stdout, stderr, warn, info }
    }

    @State private var lines: [Line] = []
    @State private var input = ""
    @State private var historyIndex: Int? = nil
    @State private var isRunning = false
    @State private var healthText: String? = nil
    @State private var healthChecked = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Color(white: 0.15))
            // Output — monospace, scrollable, auto-scroll ke bawah.
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(lines) { line in
                            Text(line.text)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(color(for: line.kind))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(line.id)
                        }
                        if lines.isEmpty {
                            Text(emptyHintText)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(Color(white: 0.5))
                                .padding(.top, 4)
                        }
                        // Anchor untuk auto-scroll.
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(8)
                }
                .onChange(of: lines.count) { _, _ in
                    withAnimation(.none) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            Divider().background(Color(white: 0.15))
            // Input baris perintah.
            HStack(spacing: 6) {
                Text(terminalSettings.mode.prompt)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.green)
                TextField(inputPlaceholder, text: $input)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(.white)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($inputFocused)
                    .onSubmit { submitInput() }
                Button { previousHistory() } label: {
                    Image(systemName: "chevron.up").font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain).help("Perintah sebelumnya")
                Button { nextHistory() } label: {
                    Image(systemName: "chevron.down").font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain).help("Perintah berikutnya")
                Button { submitInput() } label: {
                    Image(systemName: isRunning ? "stop.circle.fill" : "play.fill")
                        .font(.system(size: 13))
                        .foregroundColor(isRunning ? .red : .green)
                }
                .buttonStyle(.plain)
                .disabled(isRunning || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(isRunning ? "Sedang jalan…" : "Jalankan")
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
        }
        .frame(height: 220)
        .background(editorSettings.uiTheme.editorBackground)
        // v1.3: web view Pyodide di-mount tak terlihat (1x1, opacity 0)
        // supaya tetap di hierarchy saat panel terbuka; singleton tetap
        // mempertahankannya saat panel ditutup.
        .background(PyodideHiddenWebView().frame(width: 1, height: 1).opacity(0))
        .onAppear {
            if lines.isEmpty {
                append(.info, "CodePad Terminal v1.3 — \(terminalSettings.mode.displayName). Ketik 'help' untuk perintah bawaan.")
            }
            if terminalSettings.mode == .remote, !healthChecked {
                Task { await checkHealth() }
            }
            if terminalSettings.mode == .localPython {
                pythonRunner.ensureLoaded()
            }
        }
        .onChange(of: terminalSettings.mode) { _, newMode in
            healthChecked = false
            append(.info, "Mode terminal: \(newMode.displayName).")
            if newMode == .remote {
                Task { await checkHealth() }
            }
            if newMode == .localPython {
                pythonRunner.ensureLoaded()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .terminalExecuteRunFile)) { _ in
            runActiveFile()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Text("TERMINAL").font(.system(size: 11)).foregroundColor(Color(white: 0.75)).tracking(0.5)
            Picker("", selection: $terminalSettings.mode) {
                ForEach(TerminalSettings.Mode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 300)
            if terminalSettings.mode == .remote {
                if let health = healthText {
                    Text(health)
                        .font(.system(size: 11)).foregroundColor(Color(white: 0.6)).lineLimit(1)
                }
                Button { Task { await checkHealth() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                .help("Cek koneksi runner")
            } else if terminalSettings.mode == .localPython {
                // v1.3: status Pyodide (Memuat… / Siap / Gagal).
                Text(pythonRunner.state.displayText)
                    .font(.system(size: 11)).foregroundColor(Color(white: 0.6)).lineLimit(1)
                if case .failed = pythonRunner.state {
                    Button { pythonRunner.retryLoad() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11))
                    }
                    .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                    .help("Coba muat Pyodide lagi")
                }
            } else {
                Text("JavaScriptCore — JS murni, bukan Node")
                    .font(.system(size: 11)).foregroundColor(Color(white: 0.6)).lineLimit(1)
            }
            Spacer()
            Button { lines.removeAll() } label: {
                Image(systemName: "trash").font(.system(size: 11))
            }
            .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
            .help("Bersihkan output")
            Button { NotificationCenter.default.post(name: .toggleTerminal, object: nil) } label: {
                Image(systemName: "xmark").font(.system(size: 11))
            }
            .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
            .help("Tutup terminal")
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    // MARK: - Output helpers

    private func color(for kind: Line.Kind) -> Color {
        switch kind {
        case .input: return .green
        case .stdout: return .white
        case .stderr: return Color(red: 1.0, green: 0.45, blue: 0.45)
        case .warn: return .yellow
        case .info: return Color(white: 0.55)
        }
    }

    private func append(_ kind: Line.Kind, _ text: String) {
        // Satu string multi-baris jadi beberapa baris (supaya per baris
        // bisa di-select dan auto-scroll tetap jalan).
        let parts = text.components(separatedBy: "\n")
        for part in parts {
            // Baris kosong di tengah output dipertahankan; baris kosong
            // di ujung (trailing newline) dibuang supaya tidak menumpuk.
            lines.append(Line(kind: kind, text: part))
        }
        while lines.last?.text.isEmpty == true { lines.removeLast() }
        if lines.count > 2000 { lines.removeFirst(lines.count - 2000) }
    }

    private func appendResult(_ result: RemoteRunner.RunResult) {
        if !result.stdout.isEmpty { append(.stdout, result.stdout) }
        if !result.stderr.isEmpty { append(.stderr, result.stderr) }
        if result.exitCode != 0 {
            append(.stderr, "exit code \(result.exitCode)")
        }
    }

    // MARK: - Teks per mode

    private var emptyHintText: String {
        switch terminalSettings.mode {
        case .local:
            return "Mode Lokal (JS) — ketik kode JavaScript, Enter untuk jalan. console.log ditampilkan di sini. Bukan Node: tanpa require/fs/npm."
        case .localPython:
            return "Mode Lokal (Python) — ketik satu statement Python, Enter untuk jalan. Python beneran via Pyodide (WASM); pertama kali butuh internet untuk load runtime. File .py bisa di-run lewat tombol ▶ Run di tab bar."
        case .remote:
            return "Mode Remote (VPS) — ketik perintah shell, Enter untuk jalan di VPS. File .js/.py bisa di-run lewat tombol ▶ Run di tab bar. Isi Runner URL + Token dulu di Settings → Terminal / Runner kalau belum."
        }
    }

    private var inputPlaceholder: String {
        switch terminalSettings.mode {
        case .local:
            return "Kode JavaScript… (↑ riwayat, clear = bersihkan)"
        case .localPython:
            return "Kode Python… satu statement (↑ riwayat, clear = bersihkan)"
        case .remote:
            return "Perintah shell di VPS… (↑ riwayat, clear = bersihkan)"
        }
    }

    // MARK: - Perintah bawaan

    private func submitInput() {
        let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, !isRunning else { return }
        input = ""
        historyIndex = nil
        terminalSettings.pushHistory(command)
        append(.input, "\(terminalSettings.mode.prompt) \(command)")
        switch command.lowercased() {
        case "clear":
            lines.removeAll()
            return
        case "help":
            append(.info, helpText)
            return
        default:
            break
        }
        switch terminalSettings.mode {
        case .local:
            runLocal(code: command)
        case .localPython:
            runLocalPython(code: command)
        case .remote:
            runRemote(command: command)
        }
    }

    private var helpText: String {
        switch terminalSettings.mode {
        case .local:
            return """
            Mode Lokal (JS) — JavaScript murni di iPad:
              <kode JS>   jalankan kode, mis. console.log(1+1) atau [1,2,3].map(x => x*2)
              setTimeout / process / Buffer  shim Node dasar tersedia (v1.3)
              require('x')  tidak bisa — pakai Remote (VPS) untuk npm/require
              clear       bersihkan output
              help        tampilkan ini
            Bukan Node: tanpa npm / fs / fetch. File .py jalan di mode Lokal (Python).
            """
        case .localPython:
            return """
            Mode Lokal (Python) — Python beneran via Pyodide (WASM) di iPad:
              <kode Python>  satu statement per Enter, mis. print(1+1) atau [x*2 for x in range(3)]
              clear       bersihkan output
              help        tampilkan ini
            Batasan: butuh internet saat pertama load Pyodide; tanpa pip install package native; tanpa open()/input() file lokal. File .py lengkap di-run lewat tombol ▶ Run di tab bar.
            """
        case .remote:
            return """
            Mode Remote (VPS) — perintah shell jalan di VPS/laptop:
              <perintah>  mis. ls, pwd, node --version, python3 --version
              cd <dir>    pindah folder (diingat server antar perintah)
              clear       bersihkan output (hanya panel ini)
              help        tampilkan ini
            File aktif .js/.py di-run lewat tombol ▶ Run di tab bar.
            """
        }
    }

    // MARK: - Local JS

    private func runLocal(code: String, filePath: String? = nil) {
        isRunning = true
        Task.detached(priority: .userInitiated) {
            let result = LocalJSRunner.run(code, filePath: filePath)
            await MainActor.run {
                for line in result {
                    switch line.kind {
                    case .stdout: self.append(.stdout, line.text)
                    case .stderr: self.append(.stderr, line.text)
                    case .warn: self.append(.warn, line.text)
                    }
                }
                self.isRunning = false
            }
        }
    }

    // MARK: - Local Python (v1.3, Pyodide)

    private func runLocalPython(code: String) {
        // Beri tahu user kalau Pyodide masih loading — run di-queue oleh
        // LocalPythonRunner dan jalan otomatis begitu ready.
        if !pythonRunner.isReady {
            append(.info, "Pyodide lagi loading… (pertama kali agak lama, butuh internet) — kode akan jalan otomatis begitu siap.")
        }
        isRunning = true
        LocalPythonRunner.shared.run(code: code) { result in
            for line in result {
                switch line.kind {
                case .stdout: self.append(.stdout, line.text)
                case .stderr: self.append(.stderr, line.text)
                case .warn: self.append(.warn, line.text)
                }
            }
            self.isRunning = false
        }
    }

    // MARK: - Remote

    private func runRemote(command: String) {
        isRunning = true
        Task {
            do {
                let result = try await RemoteRunner.runCommand(settings: terminalSettings, command: command)
                appendResult(result)
            } catch {
                append(.stderr, error.localizedDescription)
            }
            isRunning = false
        }
    }

    private func checkHealth() async {
        healthChecked = true
        healthText = "mengecek runner…"
        do {
            let health = try await RemoteRunner.health(settings: terminalSettings)
            let node = health.node ?? "node tidak ada"
            let python = health.python ?? "python3 tidak ada"
            healthText = "Runner online: \(node) · \(python)"
        } catch {
            healthText = "Runner offline: \(error.localizedDescription)"
        }
    }

    // MARK: - Run file aktif (tombol ▶ Run di tab bar)

    /// Dipanggil lewat notifikasi .terminalExecuteRunFile (ContentView
    /// memastikan panel sudah terbuka dulu). Perilaku tergantung mode:
    /// - Lokal (JS) + .js → JavaScriptCore (+ Node-shim v1.3).
    /// - Lokal (Python) + .py → Pyodide di iPad (v1.3).
    /// - Mode lokal tidak cocok dengan ekstensi file → mode dialihkan
    ///   OTOMATIS ke mode lokal yang cocok (dan diberi tahu user),
    ///   supaya tombol ▶ Run selalu melakukan sesuatu.
    /// - Remote + .js/.py → POST /run-file ke VPS.
    private func runActiveFile() {
        guard let tab = fileStore.activeTab, !tab.isImage else {
            append(.stderr, "Tidak ada file aktif untuk di-run.")
            return
        }
        let ext = tab.file.fileExtension.lowercased()
        guard ext == "js" || ext == "py" else {
            append(.stderr, "Run hanya untuk file .js dan .py — file aktif: \(tab.file.name).")
            return
        }
        // Auto-switch mode lokal yang cocok (v1.3).
        if ext == "js", terminalSettings.mode == .localPython {
            terminalSettings.mode = .local
            append(.info, "Mode dialihkan ke Lokal (JS) untuk file .js.")
        } else if ext == "py", terminalSettings.mode == .local {
            terminalSettings.mode = .localPython
            append(.info, "Mode dialihkan ke Lokal (Python) untuk file .py.")
        }
        append(.input, "▶ Run \(tab.file.name) (\(terminalSettings.mode.displayName))")
        switch terminalSettings.mode {
        case .local:
            runLocal(code: tab.content, filePath: tab.file.url.path)
            return
        case .localPython:
            runLocalPython(code: tab.content)
            return
        case .remote:
            break
        }
        // Remote: node untuk .js, python3 untuk .py.
        isRunning = true
        Task {
            do {
                let result = try await RemoteRunner.runFile(
                    settings: terminalSettings,
                    filename: tab.file.name,
                    language: ext == "js" ? "node" : "python",
                    code: tab.content)
                appendResult(result)
                if result.exitCode == 0 {
                    append(.info, "Selesai — exit code 0.")
                }
            } catch {
                append(.stderr, error.localizedDescription)
            }
            isRunning = false
        }
    }

    // MARK: - Riwayat

    private func previousHistory() {
        let history = terminalSettings.history
        guard !history.isEmpty else { return }
        if let idx = historyIndex {
            historyIndex = max(0, idx - 1)
        } else {
            historyIndex = history.count - 1
        }
        input = history[historyIndex!]
    }

    private func nextHistory() {
        guard let idx = historyIndex else { return }
        if idx + 1 < terminalSettings.history.count {
            historyIndex = idx + 1
            input = terminalSettings.history[idx + 1]
        } else {
            historyIndex = nil
            input = ""
        }
    }
}

/// v1.3: me-mount WKWebView Pyodide milik LocalPythonRunner.shared sebagai
/// view 1x1 tak terlihat, supaya web view tetap berada di view hierarchy
/// saat panel terminal terbuka. Web view-nya sendiri dipertahankan oleh
/// singleton, jadi tidak dibuat ulang tiap kali panel dibuka-tutup.
private struct PyodideHiddenWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        LocalPythonRunner.shared.ensureLoaded()
        // ensureLoaded membuat web view di main thread; makeUIView sudah
        // di main thread, jadi webView pasti ada setelah ini — tapi jaga
        // dengan fallback kalau Bundle tidak punya pyodide.html.
        if let view = LocalPythonRunner.shared.webView {
            return view
        }
        return WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Notification names untuk Terminal (didefinisikan sekali, di sini).
extension Notification.Name {
    /// Minta jalankan file aktif (tombol ▶ Run, Command Palette, menu Run).
    /// ContentView menangkap ini: membuka panel terminal dulu, lalu
    /// mem-post .terminalExecuteRunFile supaya panel sudah ter-mount.
    static let runActiveFile = Notification.Name("CodePad.runActiveFile")
    /// Dieksekusi TerminalPanel setelah panel dipastikan terbuka.
    static let terminalExecuteRunFile = Notification.Name("CodePad.terminalExecuteRunFile")
}
