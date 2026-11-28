import SwiftUI

/// Settings sheet (Cmd+,). v0.3: 9router + Editor (Auto-save).
/// No extension settings — Extensions roadmap berikutnya.
struct SettingsView: View {
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var fileStore: FileStore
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
                    Text("Extensions — Coming Soon (roadmap berikutnya). Tidak ada sistem extension di v0.3.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Tentang")) {
                    Text("CodePad v0.3.1 — clone tampilan VS Code untuk iPad (SwiftUI + Monaco). v0.3.1: fix ATS (hapus NSAllowsLocalNetworking yang membatalkan NSAllowsArbitraryLoads), konten tidak lagi menumpuk status bar (safe area dihormati), preview gambar, dan satu Monaco per tab supaya isi tab selalu benar. Bukan port literal codebase VS Code: extension host, debug, dan LSP penuh belum ada.")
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
