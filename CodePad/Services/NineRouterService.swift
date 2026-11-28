import Foundation

/// Minimal OpenAI-compatible client for 9router.
/// 9router exposes a single /v1 endpoint (default http://<laptop>:20128/v1).
/// v0.1 is NON-STREAMING only — do not claim streaming until tested.
struct NineRouterService {
    struct ChatMessage: Codable {
        let role: String
        let content: String
    }
    struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
    }
    struct ChatChoice: Codable {
        let message: ChatMessage?
    }
    struct ChatResponse: Codable {
        let choices: [ChatChoice]?
    }
    struct ModelItem: Codable { let id: String }
    struct ModelsResponse: Codable { let data: [ModelItem]? }

    enum ServiceError: LocalizedError {
        case invalidURL
        case httpStatus(Int, String)
        case emptyResponse
        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Base URL 9router tidak valid. Cek Settings."
            case .httpStatus(let code, let body): return "9router HTTP \(code): \(body.prefix(200))"
            case .emptyResponse: return "9router mengembalikan jawaban kosong."
            }
        }
    }

    private static func request(url: URL, apiKey: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return r
    }

    /// GET {baseURL}/models — used to populate the model picker.
    static func fetchModels(settings: AISettings) async throws -> [String] {
        guard let url = URL(string: "\(settings.trimmedBaseURL)/models") else {
            throw ServiceError.invalidURL
        }
        let (data, response) = try await URLSession.shared.data(for: request(url: url, apiKey: settings.apiKey))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServiceError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1,
                                         String(data: data, encoding: .utf8) ?? "")
        }
        let decoded = try JSONDecoder().decode(ModelsResponse.self, from: data)
        return (decoded.data ?? []).map { $0.id }.sorted()
    }

    /// POST {baseURL}/chat/completions — non-streaming.
    static func chat(settings: AISettings, model: String,
                     messages: [ChatMessage]) async throws -> String {
        guard let url = URL(string: "\(settings.trimmedBaseURL)/chat/completions") else {
            throw ServiceError.invalidURL
        }
        var req = request(url: url, apiKey: settings.apiKey)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        let body = ChatRequest(model: model, messages: messages, stream: false)
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ServiceError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1,
                                         String(data: data, encoding: .utf8) ?? "")
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let text = decoded.choices?.first?.message?.content, !text.isEmpty else {
            throw ServiceError.emptyResponse
        }
        return text
    }
}
