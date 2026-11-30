import SwiftUI

/// Terminal panel (v1.2) — panel bawah ala VS Code, BUKAN placeholder lagi.
/// Dua lapis (jujur di UI + README):
/// - Lokal (JS): JavaScript murni via JavaScriptCore — tanpa require/fs/npm.
/// - Remote (VPS): perintah + file .js/.py dikirim ke codepad-runner di
///   VPS/laptop (Node/Python beneran), output kembali ke panel ini.
/// Panel dibuka dari StatusBar / Command Palette / menu Run, dan otomatis
/// terbuka saat tombol ▶ Run ditekan untuk file aktif.
struct TerminalPanel: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var terminalSettings = TerminalSettings.shared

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
                            Text(terminalSettings.mode == .local
                                 ? "Mode Lokal (JS) — ketik kode JavaScript, Enter untuk jalan. console.log ditampilkan di sini. Bukan Node: tanpa require/fs/npm."
                                 : "Mode Remote (VPS) — ketik perintah shell, Enter untuk jalan di VPS. File .js/.py bisa di-run lewat tombol ▶ Run di tab bar. Isi Runner URL + Token dulu di Settings → Terminal / Runner kalau belum.")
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
                Text(terminalSettings.mode == .local ? "js>" : "$")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.green)
                TextField(terminalSettings.mode == .local
                          ? "Kode JavaScript… (↑ riwayat, clear = bersihkan)"
                          : "Perintah shell di VPS… (↑ riwayat, clear = bersihkan)",
                          text: $input)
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
        .background(Color(hex: 0x1E1E1E))
        .onAppear {
            if lines.isEmpty {
                append(.info, "CodePad Terminal v1.2 — \(terminalSettings.mode.displayName). Ketik 'help' untuk perintah bawaan.")
            }
            if terminalSettings.mode == .remote, !healthChecked {
                Task { await checkHealth() }
            }
        }
        .onChange(of: terminalSettings.mode) { _, newMode in
            healthChecked = false
            append(.info, "Mode terminal: \(newMode.displayName).")
            if newMode == .remote {
                Task { await checkHealth() }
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
            .frame(width: 220)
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

    // MARK: - Perintah bawaan

    private func submitInput() {
        let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, !isRunning else { return }
        input = ""
        historyIndex = nil
        terminalSettings.pushHistory(command)
        append(.input, "\(terminalSettings.mode == .local ? "js>" : "$") \(command)")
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
        if terminalSettings.mode == .local {
            runLocal(code: command)
        } else {
            runRemote(command: command)
        }
    }

    private var helpText: String {
        if terminalSettings.mode == .local {
            return """
            Mode Lokal (JS) — JavaScript murni di iPad:
              <kode JS>   jalankan kode, mis. console.log(1+1) atau [1,2,3].map(x => x*2)
              clear       bersihkan output
              help        tampilkan ini
            Bukan Node: tanpa require / fs / process / npm. File .py tidak bisa jalan di mode ini.
            """
        }
        return """
        Mode Remote (VPS) — perintah shell jalan di VPS/laptop:
          <perintah>  mis. ls, pwd, node --version, python3 --version
          cd <dir>    pindah folder (diingat server antar perintah)
          clear       bersihkan output (hanya panel ini)
          help        tampilkan ini
        File aktif .js/.py di-run lewat tombol ▶ Run di tab bar.
        """
    }

    // MARK: - Local JS

    private func runLocal(code: String) {
        isRunning = true
        Task.detached(priority: .userInitiated) {
            let result = LocalJSRunner.run(code)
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
    /// - Lokal + .js → JavaScriptCore. Lokal + .py → pesan jelas.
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
        append(.input, "▶ Run \(tab.file.name) (\(terminalSettings.mode.displayName))")
        if terminalSettings.mode == .local {
            if ext == "py" {
                append(.stderr, "Python tidak bisa jalan di iPad (mode Lokal hanya JavaScript). Ganti ke mode Remote (VPS) atau jalankan file ini di VPS.")
                return
            }
            runLocal(code: tab.content)
            return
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

/// Notification names untuk Terminal (didefinisikan sekali, di sini).
extension Notification.Name {
    /// Minta jalankan file aktif (tombol ▶ Run, Command Palette, menu Run).
    /// ContentView menangkap ini: membuka panel terminal dulu, lalu
    /// mem-post .terminalExecuteRunFile supaya panel sudah ter-mount.
    static let runActiveFile = Notification.Name("CodePad.runActiveFile")
    /// Dieksekusi TerminalPanel setelah panel dipastikan terbuka.
    static let terminalExecuteRunFile = Notification.Name("CodePad.terminalExecuteRunFile")
}
