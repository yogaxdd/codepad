import SwiftUI

/// Settings sheet (Cmd+,). v0.3: 9router + Editor (Auto-save).
/// No extension settings — Extensions roadmap berikutnya.
struct SettingsView: View {
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared
    @ObservedObject private var extensionSettings = ExtensionSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var testResult: String?
    @State private var isTesting = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Editor")) {
                    Toggle("Auto-save", isOn: $fileStore.autoSaveEnabled)
                    Text("ON: file tersimpan otomatis 1 detik setelah berhenti mengetik. OFF: simpan manual lewat Cmd+S atau tap dot di tab.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Toggle("Word Wrap", isOn: $editorSettings.wordWrap)
                    Toggle("Minimap", isOn: $editorSettings.showMinimap)
                    Picker("Ukuran font", selection: $editorSettings.fontSize) {
                        Text("12").tag(12)
                        Text("14").tag(14)
                        Text("16").tag(16)
                        Text("18").tag(18)
                    }
                    .pickerStyle(.segmented)
                    Picker("Tema editor", selection: $editorSettings.themeId) {
                        Text("Dark").tag("vs-dark")
                        Text("Light").tag("vs")
                        Text("Monokai").tag("monokai")
                        Text("Solarized Dark").tag("solarized-dark")
                    }
                    .pickerStyle(.menu)
                    .onChange(of: editorSettings.themeId) { _, newValue in
                        extensionSettings.themeId = newValue
                    }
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
                Section(header: Text("Terminal")) {
                    Text("Terminal — Coming Soon (roadmap berikutnya).")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Extensions")) {
                    Text("4 extension bawaan di panel Extensions (ikon kotak di Activity Bar): Theme Pack, Snippet Pack, Word Count, TODO Highlighter. Bukan Marketplace VS Code — tidak ada install/download extension dari luar.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Tentang")) {
                    Text("CodePad v1.0.0 — clone tampilan VS Code untuk iPad (SwiftUI + Monaco). v1.0: Find in file, word wrap/minimap/font, breadcrumbs, Rename/Duplicate, Open File, template file, Open Recent, session restore, Extensions bawaan, chat history AI + streaming + @-mention file, Share, Status Bar lengkap, Command Palette. Bukan port literal codebase VS Code: Terminal asli, Git penuh, dan Extension Marketplace VS Code belum ada.")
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
