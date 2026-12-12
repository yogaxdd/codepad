import SwiftUI

/// Settings sheet (Cmd+,). v0.3: 9router + Editor (Auto-save).
/// No extension settings — Extensions roadmap berikutnya.
struct SettingsView: View {
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared
    @ObservedObject private var extensionSettings = ExtensionSettings.shared
    @ObservedObject private var terminalSettings = TerminalSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var testResult: String?
    @State private var isTesting = false
    @State private var runnerTestResult: String?
    @State private var isTestingRunner = false

    /// Versi app dari bundle (v1.9) — jangan hardcode "v1.x" di teks
    /// Tentang, supaya tidak tertinggal tiap rilis (pelajaran v1.8:
    /// Info.plist sudah pakai $(MARKETING_VERSION)/
    /// $(CURRENT_PROJECT_VERSION), teks Tentang harus ikut membaca
    /// bundle, bukan literal).
    private var appVersionText: String {
        let d = Bundle.main.infoDictionary
        let short = d?["CFBundleShortVersionString"] as? String ?? "?"
        let build = d?["CFBundleVersion"] as? String ?? "?"
        return "v\(short) (build \(build))"
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Editor")) {
                    Toggle("Auto-save", isOn: $fileStore.autoSaveEnabled)
                    Text("ON: file tersimpan otomatis 1 detik setelah berhenti mengetik. OFF: simpan manual lewat Cmd+S atau tap dot di tab.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Toggle("Format saat simpan", isOn: $editorSettings.formatOnSave)
                    Text("ON: tiap kali file disimpan (auto-save / Cmd+S), editor memformat dulu lalu menulis ~0,7 detik kemudian. Bahasa tanpa formatter (mis. Swift) tetap tersimpan normal. OFF: save seperti biasa, tanpa format.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Toggle("Word Wrap", isOn: $editorSettings.wordWrap)
                    Toggle("Minimap", isOn: $editorSettings.showMinimap)
                    Toggle("IntelliSense — saran kode otomatis", isOn: $editorSettings.intelliSense)
                    Text("ON: Monaco menampilkan saran kode saat mengetik (JS/TS/JSON/HTML/CSS). OFF: ketik tanpa popup saran. Bahasa tanpa language service Monaco (Swift, Python) tetap tidak punya saran.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Picker("Ukuran font", selection: $editorSettings.fontSize) {
                        Text("12").tag(12)
                        Text("14").tag(14)
                        Text("16").tag(16)
                        Text("18").tag(18)
                    }
                    .pickerStyle(.segmented)
                    Picker("Tema (editor + seluruh UI)", selection: $editorSettings.themeId) {
                        Text("Dark Modern").tag("dark-modern")
                        Text("Dark").tag("vs-dark")
                        Text("Light").tag("vs")
                        Text("Monokai").tag("monokai")
                        Text("Solarized Dark").tag("solarized-dark")
                        Text("One Dark Pro").tag("one-dark-pro")
                    }
                    .pickerStyle(.menu)
                    .onChange(of: editorSettings.themeId) { _, newValue in
                        extensionSettings.themeId = newValue
                    }
                    Text("v1.7: tema mengubah editor Monaco DAN seluruh UI (Sidebar, Activity Bar, Status Bar, panel AI). Default baru: Dark Modern — user yang sudah pernah memilih tema tidak dipaksa pindah. Light hanya mengubah Monaco; chrome tetap gelap supaya teks putih tetap terbaca.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("AI Agent — 9router")) {
                    Text("9router jalan di laptop kamu (bukan di iPad). Isi IP Tailscale laptop di Base URL. API Key dibuat di dashboard 9router (Endpoint & Key).")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    TextField("Base URL", text: $aiSettings.baseURL)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    SecureField("API Key 9router", text: $aiSettings.apiKey)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    Picker("Model", selection: $aiSettings.model) {
                        ForEach(AISettings.gptModels) { m in
                            Text(m.displayName).tag(m.id)
                        }
                    }
                    .pickerStyle(.menu)
                    Text("Model yang dikirim ke 9router: \(aiSettings.model)")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Toggle("Sertakan file aktif sebagai konteks", isOn: $aiSettings.includeActiveFile)
                    Toggle("Auto-apply — terapkan perubahan AI langsung", isOn: $aiSettings.autoApply)
                    Text("ON: jawaban AI yang berisi file utuh langsung diterapkan ke file aktif (tanpa Lihat Diff), dengan banner \"Urungkan\" + garis hijau di editor. Kalau kamu pindah tab atau mengedit file saat AI membalas, auto-apply dibatalkan. Default OFF.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Toggle("Agent Mode — AI bisa baca file & jalankan perintah", isOn: $aiSettings.agentMode)
                    Text("ON: AI melihat struktur folder project, bisa membaca file lewat [READ: path] (maks 5 file/ronde) dan menjalankan perintah lewat [RUN: perintah] — perintah baca saja (ls, pwd, cat) langsung jalan; Python/JS/Remote minta Izinkan/Tolak dulu; perintah berbahaya (rm, format, curl) ditolak otomatis. Maks 3 ronde per pesan. Default OFF.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Button(isTesting ? "Mengetes…" : "Tes koneksi (GET /v1/models)") {
                        Task { await testConnection() }
                    }
                    .disabled(isTesting || !aiSettings.isConfigured)
                    if let result = testResult {
                        Text(result).font(.system(size: 12)).foregroundColor(.secondary)
                    }
                    // v0.3.1: root cause ATS yang sebenarnya — v0.3 berisi
                    // NSAllowsLocalNetworking BERSAMAAN dengan
                    // NSAllowsArbitraryLoads; sejak iOS 10, kehadiran key
                    // itu membuat sistem MENGABAIKAN NSAllowsArbitraryLoads,
                    // dan LocalNetworking hanya mengizinkan alamat lokal
                    // (bukan IP publik 43.134.95.180). v0.3.1 menghapus key
                    // itu, jadi hanya NSAllowsArbitraryLoads yang tersisa.
                    Text("Kalau Tes koneksi masih gagal setelah update: uninstall CodePad dulu, baru install ulang — iOS kadang tidak mengganti Info.plist saat install timpa, jadi aturan ATS lama tetap dipakai.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Terminal / Runner")) {
                    Text("Terminal v1.3 punya 3 mode: Lokal (JS) = JavaScript murni di iPad (+ shim Node dasar: setTimeout, process, Buffer — tanpa npm/require); Lokal (Python) = Python beneran via Pyodide (WASM) di iPad — butuh internet saat pertama load runtime, tanpa pip install package native; Remote (VPS) = perintah & file .js/.py dikirim ke codepad-runner di VPS/laptop, di sana Node/Python beneran yang jalan. Folder codepad-runner/ di repo berisi servernya (Python stdlib).")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Picker("Mode terminal", selection: $terminalSettings.mode) {
                        ForEach(TerminalSettings.Mode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Runner URL — isi IP Tailscale VPS, misal http://100.x.x.x:20129. Lebih aman dari IP publik; IP publik http://43.134.95.180:20129 bisa dipakai tapi WAJIB token kuat + firewall.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    TextField("Runner URL", text: $terminalSettings.runnerURL)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    SecureField("Token runner (CODEPAD_TOKEN di server)", text: $terminalSettings.runnerToken)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    Button(isTestingRunner ? "Mengetes…" : "Tes runner (GET /health)") {
                        Task { await testRunner() }
                    }
                    .disabled(isTestingRunner)
                    if let result = runnerTestResult {
                        Text(result).font(.system(size: 12)).foregroundColor(.secondary)
                    }
                }
                Section(header: Text("Extensions")) {
                    Text("4 extension bawaan di panel Extensions (ikon kotak di Activity Bar): Theme Pack, Snippet Pack, Word Count, TODO Highlighter. Bukan Marketplace VS Code — tidak ada install/download extension dari luar.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Tentang")) {
                    Text("CodePad \(appVersionText) — clone tampilan VS Code untuk iPad (SwiftUI + Monaco). v1.9: Agent Mode ala opencode (toggle di panel AI — AI melihat struktur folder project, bisa membaca file [READ:] dan menjalankan perintah [RUN:] — perintah baca saja auto-jalan, yang lain minta Izinkan/Tolak, perintah berbahaya ditolak; maks 3 ronde, 5 file, 3 perintah per ronde), breadcrumb bisa diklik (tap folder = buka di Explorer + highlight), terminal: ganti mode cepat + Clear sudah ada sejak v1.2/v1.3 (Picker mode + tombol trash di header terminal). v1.8: IntelliSense + toggle ON/OFF (saran kode otomatis Monaco, JS/TS/JSON/HTML/CSS), zoom font (Cmd+=/-/0, menu View + Command Palette), Save All (Cmd+Shift+S), Rename File (F2), Recent (Ctrl+R/Cmd+R — file + folder terakhir, juga di Command Palette), Problems panel beneran (diagnostics Monaco + marker TODO/FIXME, tap baris = lompat ke baris, angka error/warning ikut tampil di Status Bar), drag & drop file dari Explorer ke chat AI (jadi lampiran @-mention), menu lengkap (File/Edit/Run/Terminal/View/Help), sapaan AI berdasarkan jam + perintah / (/fix, /explain, /test, /doc, /refactor, /optimize), video preview (MP4/MOV/M4V, AVPlayer — WebM tidak didukung iOS). v1.7: Auto-apply AI (toggle di panel AI — perubahan langsung masuk ke file + banner Urungkan + garis hijau inline; batal otomatis kalau kamu pindah tab / edit file saat AI membalas), Riwayat Chat sebagai sesi (pilih ulang, Rename, Pin, Hapus — migrasi otomatis dari riwayat lama), tema full UI + 2 tema baru (Dark Modern = default baru, One Dark Pro; total 6 — Light hanya mengubah Monaco, chrome tetap gelap), model picker di bawah dekat input + animasi mengetik. v1.6: Welcome page (logo + Open Folder / New File / Open File… + Recent + shortcut), Close Tab (Cmd+W — tab terakhir ditutup = editor bersih + Welcome page), ikon + warna file per tipe di Explorer/tab/Search/Command Palette, Go to Symbol (Ctrl+Shift+O). v1.5: Split Editor (kolom kanan, hanya tab yang berbeda dari kiri), Go to Line (sheet / Cmd+G), Format on Save (toggle di Editor), riwayat terminal tersimpan antar restart. v1.4: Markdown Preview (marked.js), Format Document (formatter bawaan Monaco), Outline (Swift/JS/Python/Markdown/HTML), Riwayat File (undo perubahan AI, di memori saja), Zen Mode, cabang git asli dari .git/HEAD. v1.3: Python lokal via Pyodide (WASM, butuh internet pertama kali) + Node-shim untuk JS lokal (setTimeout/process/Buffer; require tetap butuh Remote). v1.2: Terminal — panel bawah dengan mode Lokal (JS) dan Remote (Node/Python beneran lewat codepad-runner di VPS, folder codepad-runner/ di repo). v1.1: Live Server localhost:8080 + preview kanan auto-reload. Bukan port literal codebase VS Code: Git penuh dan Extension Marketplace VS Code belum ada.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") { dismiss() }
                }
            }
        }
    }

    /// Tes runner (GET /health, tanpa token) — tampilkan versi node/python.
    private func testRunner() async {
        isTestingRunner = true
        defer { Task { @MainActor in isTestingRunner = false } }
        do {
            let health = try await RemoteRunner.health(settings: terminalSettings)
            await MainActor.run {
                runnerTestResult = "Runner online: node \(health.node ?? "tidak ada") · python3 \(health.python ?? "tidak ada")."
            }
        } catch {
            await MainActor.run { runnerTestResult = "Gagal: \(error.localizedDescription)" }
        }
    }

    private func testConnection() async {
        isTesting = true
        defer { Task { @MainActor in isTesting = false } }
        do {
            let models = try await NineRouterService.fetchModels(settings: aiSettings)
            await MainActor.run {
                testResult = "Terhubung! \(models.count) model tersedia."
                aiSettings.availableModels = models
                if aiSettings.model.isEmpty, let first = models.first { aiSettings.model = first }
            }
        } catch {
            await MainActor.run { testResult = "Gagal: \(error.localizedDescription)" }
        }
    }
}
