import Foundation

/// Client HTTP ke codepad-runner di VPS/laptop (v1.2).
/// Runner-nya ada di folder `codepad-runner/` di repo ini (Python stdlib).
/// Auth: header `X-CodePad-Token`. Timeout 60 detik (server timeout 55).
struct RemoteRunner {
    struct Health: Codable {
        let ok: Bool
        let node: String?
        let python: String?
    }
    struct RunResult: Codable {
        let stdout: String
        let stderr: String
        let exitCode: Int
        let cwd: String?
    }
    struct RunFileRequest: Codable {
        let filename: String
        let language: String   // "node" | "python"
        let code: String
    }
    struct RunCommandRequest: Codable {
        let command: String
    }

    enum RunnerError: LocalizedError {
        case invalidURL
        case notConfigured
        case unauthorized
        case httpStatus(Int, String)
        case network(Error)
        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Runner URL tidak valid. Cek Settings → Terminal / Runner."
            case .notConfigured: return "Runner belum dikonfigurasi — isi Runner URL + Token di Settings → Terminal / Runner."
            case .unauthorized: return "Token salah (HTTP 401) — cek token di Settings & di server runner."
            case .httpStatus(let code, let body): return "Runner HTTP \(code): \(body.prefix(200))"
            case .network(let e): return "Tidak bisa terhubung ke runner — cek VPS nyala & URL-nya (\(e.localizedDescription))."
            }
        }
    }

    private static func request(url: URL, token: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(token, forHTTPHeaderField: "X-CodePad-Token")
        r.timeoutInterval = 60
        return r
    }

    private static func data(for req: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw RunnerError.network(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw RunnerError.httpStatus(-1, "Tidak ada respons HTTP.")
        }
        if http.statusCode == 401 { throw RunnerError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw RunnerError.httpStatus(http.statusCode,
                                         String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    /// GET /health — tidak butuh token di sisi server, jadi cek ini
    /// bisa jalan sebelum token diisi (untuk status "online/offline").
    static func health(settings: TerminalSettings) async throws -> Health {
        guard let url = URL(string: "\(settings.trimmedRunnerURL)/health") else {
            throw RunnerError.invalidURL
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        let data = try await data(for: req)
        return try JSONDecoder().decode(Health.self, from: data)
    }

    /// POST /run — satu perintah shell di VPS (cwd dipertahankan server).
    static func runCommand(settings: TerminalSettings, command: String) async throws -> RunResult {
        guard settings.isRunnerConfigured,
              let url = URL(string: "\(settings.trimmedRunnerURL)/run") else {
            throw settings.isRunnerConfigured ? RunnerError.invalidURL : RunnerError.notConfigured
        }
        var req = request(url: url, token: settings.runnerToken)
        req.httpMethod = "POST"
        req.httpBody = try JSONEncoder().encode(RunCommandRequest(command: command))
        let data = try await data(for: req)
        return try JSONDecoder().decode(RunResult.self, from: data)
    }

    /// POST /run-file — jalankan isi file aktif di VPS (node / python3).
    static func runFile(settings: TerminalSettings, filename: String,
                        language: String, code: String) async throws -> RunResult {
        guard settings.isRunnerConfigured,
              let url = URL(string: "\(settings.trimmedRunnerURL)/run-file") else {
            throw settings.isRunnerConfigured ? RunnerError.invalidURL : RunnerError.notConfigured
        }
        var req = request(url: url, token: settings.runnerToken)
        req.httpMethod = "POST"
        req.httpBody = try JSONEncoder().encode(
            RunFileRequest(filename: filename, language: language, code: code))
        let data = try await data(for: req)
        return try JSONDecoder().decode(RunResult.self, from: data)
    }
}
