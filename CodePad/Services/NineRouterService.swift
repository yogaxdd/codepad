import Foundation

/// Minimal OpenAI-compatible client for 9router.
/// 9router exposes a single /v1 endpoint (default http://<laptop>:20128/v1).
/// v1.0: streaming (SSE) via chatStream, dengan fallback otomatis ke
/// chat() non-streaming kalau streaming gagal total sebelum ada delta.
/// JANGAN klaim streaming jalan sebelum dites ke 9router asli.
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
    /// Chunk SSE streaming: {"choices":[{"delta":{"content":"..."}}]}.
    /// Chunk pertama biasanya hanya {"role":"assistant"} tanpa content.
    struct StreamDelta: Codable {
        let content: String?
    }
    struct StreamChoice: Codable {
        let delta: StreamDelta?
    }
    struct StreamResponse: Codable {
        let choices: [StreamChoice]?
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

    /// POST {baseURL}/chat/completions — streaming (SSE).
    /// Mengirim stream: true lalu membaca baris "data: {...}" dari
    /// URLSession.bytes, memanggil onDelta per potongan konten, dan
    /// mengembalikan jawaban lengkap yang sudah digabung.
    /// Berhenti di "data: [DONE]". Baris komentar SSE (": ...") dan
    /// chunk tanpa content (mis. hanya role) dilewati.
    /// THROWS kalau: URL tidak valid, HTTP bukan 2xx, atau tidak ada
    /// satu pun delta yang berhasil di-parse (mis. server mengabaikan
    /// stream:true dan mengembalikan JSON biasa, atau format SSE-nya
    /// tidak dikenali). Pemanggil WAJIB fallback ke chat() dalam
    /// kasus itu — jangan tampilkan jawaban kosong ke user.
    static func chatStream(settings: AISettings, model: String,
                           messages: [ChatMessage],
                           onDelta: @escaping (String) -> Void) async throws -> String {
        guard let url = URL(string: "\(settings.trimmedBaseURL)/chat/completions") else {
            throw ServiceError.invalidURL
        }
        var req = request(url: url, apiKey: settings.apiKey)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        let body = ChatRequest(model: model, messages: messages, stream: true)
        req.httpBody = try JSONEncoder().encode(body)
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            var errorBody = ""
            for try await line in bytes.lines { errorBody += line + "\n" }
            throw ServiceError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1,
                                         errorBody)
        }
        var full = ""
        for try await line in bytes.lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("data:") else { continue }
            let payload = trimmed.dropFirst("data:".count)
                .trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let chunk = try? JSONDecoder().decode(StreamResponse.self, from: data),
                  let delta = chunk.choices?.first?.delta?.content,
                  !delta.isEmpty else { continue }
            full += delta
            onDelta(delta)
        }
        guard !full.isEmpty else {
            throw ServiceError.emptyResponse
        }
        return full
    }
}
