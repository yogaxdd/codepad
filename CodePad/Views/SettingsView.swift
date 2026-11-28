import SwiftUI

/// Settings sheet (Cmd+,). v0.1 scope: 9router connection only.
/// No extension settings — Extensions are v0.3.
struct SettingsView: View {
    @EnvironmentObject private var aiSettings: AISettings
    @Environment(\.dismiss) private var dismiss
    @State private var testResult: String?
    @State private var isTesting = false

    var body: some View {
        NavigationView {
            Form {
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
                    TextField("Model", text: $aiSettings.model)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    Toggle("Sertakan file aktif sebagai konteks", isOn: $aiSettings.includeActiveFile)
                    Button(isTesting ? "Mengetes…" : "Tes koneksi (GET /v1/models)") {
                        Task { await testConnection() }
                    }
                    .disabled(isTesting || !aiSettings.isConfigured)
                    if let result = testResult {
                        Text(result).font(.system(size: 12)).foregroundColor(.secondary)
                    }
                }
                Section(header: Text("Terminal")) {
                    Text("Terminal — Coming Soon (roadmap berikutnya).")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Extensions")) {
                    Text("Extensions — Coming Soon (v0.3). Tidak ada sistem extension di v0.1.")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                }
                Section(header: Text("Tentang")) {
                    Text("CodePad v0.2.0 — clone tampilan VS Code untuk iPad (SwiftUI + Monaco). v0.2: Open Folder — buka folder proyek dari Files, edit/save langsung ke file asli. Bukan port literal codebase VS Code: extension host, debug, dan LSP penuh belum ada.")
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
