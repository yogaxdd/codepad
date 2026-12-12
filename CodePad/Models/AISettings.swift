import Foundation
import Combine

/// Settings for the built-in AI agent panel. Values live in UserDefaults.
/// No real key is ever hard-coded — the default Base URL is a placeholder
/// (100.x.x.x) that the user replaces with their laptop's Tailscale IP.
///
/// v0.3: model fokus GPT saja — picker hanya berisi 6 model di bawah ini.
/// API call tetap mengirim ID model (bukan nama ramah). Tes koneksi
/// (GET /v1/models) di Settings hanya untuk verifikasi koneksi, picker
/// TIDAK mengikuti hasil fetch itu.
struct GPTModel: Identifiable, Hashable {
    let id: String
    let displayName: String
}

final class AISettings: ObservableObject {
    static let gptModels: [GPTModel] = [
        GPTModel(id: "cx/gpt-5.6-sol", displayName: "GPT 5.6 Sol"),
        GPTModel(id: "cx/gpt-6-sol", displayName: "GPT 6 Sol"),
        GPTModel(id: "cx/gpt-6-astra", displayName: "GPT 6 Astra"),
        GPTModel(id: "cx/gpt-6.1-sol", displayName: "GPT 6.1 Sol"),
        GPTModel(id: "cx/gpt-6.2-astra", displayName: "GPT 6.2 Astra"),
        GPTModel(id: "cx/gpt-6.2-sol", displayName: "GPT 6.2 Sol"),
    ]
    static let defaultModelID = "cx/gpt-6-sol"

    /// Model terpilih sebagai GPTModel (fallback ke default kalau ID yang
    /// tersimpan tidak ada di daftar — mis. model lama sebelum v0.3).
    var selectedModel: GPTModel {
        Self.gptModels.first { $0.id == model }
            ?? GPTModel(id: Self.defaultModelID, displayName: "GPT 6 Sol")
    }

    static func displayName(for id: String) -> String {
        gptModels.first { $0.id == id }?.displayName ?? id
    }

    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "ai.baseURL") }
    }
    @Published var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: "ai.apiKey") }
    }
    @Published var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "ai.model") }
    }
    @Published var includeActiveFile: Bool {
        didSet { UserDefaults.standard.set(includeActiveFile, forKey: "ai.includeActiveFile") }
    }
    /// Auto-apply AI (v1.7): kalau ON dan AI membalas dengan blok kode
    /// (file utuh), perubahan LANGSUNG diterapkan ke file aktif tanpa
    /// buka sheet Diff dulu — plus banner "Urungkan" + garis hijau
    /// inline di editor. Default OFF (perilaku lama: Lihat Diff manual).
    @Published var autoApply: Bool {
        didSet { UserDefaults.standard.set(autoApply, forKey: "codepad.ai.autoApply") }
    }
    /// Agent Mode ala opencode (v1.9, port LuminaCode v2.7): kalau ON,
    /// AI melihat struktur folder project, bisa membaca file lewat
    /// [READ: path] dan menjalankan perintah lewat [RUN: perintah] —
    /// perintah baca saja auto-jalan, yang lain minta Izinkan/Tolak,
    /// perintah berbahaya ditolak. Default OFF (chat biasa v1.7/v1.8).
    @Published var agentMode: Bool {
        didSet { UserDefaults.standard.set(agentMode, forKey: "codepad.ai.agentMode") }
    }
    /// Hasil GET /v1/models terakhir — hanya info verifikasi koneksi,
    /// BUKAN sumber daftar picker (picker = gptModels di atas).
    @Published var availableModels: [String] = []

    init() {
        self.baseURL = UserDefaults.standard.string(forKey: "ai.baseURL")
            ?? "http://100.x.x.x:20128/v1"
        self.apiKey = UserDefaults.standard.string(forKey: "ai.apiKey") ?? ""
        let storedModel = UserDefaults.standard.string(forKey: "ai.model") ?? ""
        // Default GPT 6 Sol; model lama yang tidak ada di daftar v0.3
        // dimigrasikan ke default supaya picker selalu valid.
        if storedModel.isEmpty || !Self.gptModels.contains(where: { $0.id == storedModel }) {
            self.model = Self.defaultModelID
        } else {
            self.model = storedModel
        }
        self.includeActiveFile = UserDefaults.standard.bool(forKey: "ai.includeActiveFile")
        // Default ON on first launch: UserDefaults.bool returns false when
        // the key does not exist, so treat "never set" as true.
        if UserDefaults.standard.object(forKey: "ai.includeActiveFile") == nil {
            self.includeActiveFile = true
        }
        // Auto-apply default OFF — perilaku lama (Lihat Diff manual)
        // yang jalan sampai user sengaja menyalakannya.
        self.autoApply = UserDefaults.standard.object(forKey: "codepad.ai.autoApply") == nil
            ? false : UserDefaults.standard.bool(forKey: "codepad.ai.autoApply")
        // Agent Mode default OFF — chat biasa yang jalan sampai user
        // sengaja menyalakannya (sama seperti auto-apply).
        self.agentMode = UserDefaults.standard.object(forKey: "codepad.ai.agentMode") == nil
            ? false : UserDefaults.standard.bool(forKey: "codepad.ai.agentMode")
    }

    /// Base URL without a trailing slash, for building /v1/... paths.
    var trimmedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var isConfigured: Bool {
        !apiKey.isEmpty && !baseURL.contains("100.x.x.x") && URL(string: trimmedBaseURL) != nil
    }
}
