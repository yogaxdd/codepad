import Foundation
import Combine

/// Settings Terminal (v1.2): mode Lokal/Remote + kredensial runner.
/// Pola yang sama seperti AISettings/EditorSettings — singleton,
/// nilai hidup di UserDefaults. Token TIDAK pernah di-hardcode.
final class TerminalSettings: ObservableObject {
    static let shared = TerminalSettings()

    enum Mode: String, CaseIterable {
        case local = "local"          // JavaScriptCore di iPad (JS murni)
        case localPython = "localPython" // Pyodide di iPad (Python beneran, WASM)
        case remote = "remote"        // Runner di VPS/laptop (Node/Python beneran)

        var displayName: String {
            switch self {
            case .local: return "Lokal (JS)"
            case .localPython: return "Lokal (Python)"
            case .remote: return "Remote (VPS)"
            }
        }

        /// Prompt terminal per mode.
        var prompt: String {
            switch self {
            case .local: return "js>"
            case .localPython: return "py>"
            case .remote: return "$"
            }
        }
    }

    @Published var mode: Mode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "codepad.terminal.mode") }
    }
    /// URL runner di VPS/laptop. Default placeholder — user ganti dengan
    /// IP Tailscale VPS-nya, mis. http://100.x.x.x:20129.
    @Published var runnerURL: String {
        didSet { UserDefaults.standard.set(runnerURL, forKey: "codepad.terminal.runnerURL") }
    }
    @Published var runnerToken: String {
        didSet { UserDefaults.standard.set(runnerToken, forKey: "codepad.terminal.runnerToken") }
    }

    /// Riwayat perintah terminal (maks 50, terbaru di akhir).
    @Published private(set) var history: [String] {
        didSet { UserDefaults.standard.set(history, forKey: "codepad.terminal.history") }
    }

    func pushHistory(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Jangan duplikasi perintah yang sama berturut-turut.
        if history.last == trimmed { return }
        history.append(trimmed)
        if history.count > 50 { history.removeFirst(history.count - 50) }
    }

    private init() {
        let defaults = UserDefaults.standard
        let storedMode = defaults.string(forKey: "codepad.terminal.mode") ?? Mode.local.rawValue
        self.mode = Mode(rawValue: storedMode) ?? .local
        self.runnerURL = defaults.string(forKey: "codepad.terminal.runnerURL")
            ?? "http://100.64.0.1:20129"
        self.runnerToken = defaults.string(forKey: "codepad.terminal.runnerToken") ?? ""
        self.history = defaults.stringArray(forKey: "codepad.terminal.history") ?? []
    }

    /// Runner URL tanpa trailing slash, untuk membangun /health, /run, /run-file.
    var trimmedRunnerURL: String {
        runnerURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var isRunnerConfigured: Bool {
        !runnerToken.isEmpty
            && !runnerURL.contains("100.64.0.1")
            && URL(string: trimmedRunnerURL) != nil
    }
}
