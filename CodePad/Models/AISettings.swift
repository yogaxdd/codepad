import Foundation
import Combine

/// Settings for the built-in AI agent panel. Values live in UserDefaults.
/// No real key is ever hard-coded — the default Base URL is a placeholder
/// (100.x.x.x) that the user replaces with their laptop's Tailscale IP.
final class AISettings: ObservableObject {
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
    @Published var availableModels: [String] = []

    init() {
        self.baseURL = UserDefaults.standard.string(forKey: "ai.baseURL")
            ?? "http://100.x.x.x:20128/v1"
        self.apiKey = UserDefaults.standard.string(forKey: "ai.apiKey") ?? ""
        self.model = UserDefaults.standard.string(forKey: "ai.model") ?? ""
        self.includeActiveFile = UserDefaults.standard.bool(forKey: "ai.includeActiveFile")
        // Default ON on first launch: UserDefaults.bool returns false when
        // the key does not exist, so treat "never set" as true.
        if UserDefaults.standard.object(forKey: "ai.includeActiveFile") == nil {
            self.includeActiveFile = true
        }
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
