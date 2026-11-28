import SwiftUI

/// AI Agent panel (right side, toggle via sparkles icon).
/// Talks to 9router via its OpenAI-compatible /v1/chat/completions endpoint.
/// v0.1: NON-STREAMING only. "Apply ke editor" inserts the last assistant
/// reply into Monaco at the cursor (via NotificationCenter -> ContentView).
struct ChatEntry: Identifiable {
    let id = UUID()
    let role: String // "user" | "assistant" | "system"
    let text: String
}

struct AIAgentPanel: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var aiSettings: AISettings
    @State private var messages: [ChatEntry] = []
    @State private var input = ""
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: "sparkles").foregroundColor(.yellow)
                Text("AI AGENT").font(.system(size: 11)).foregroundColor(Color(white: 0.75)).tracking(0.5)
                Spacer()
                Button { Task { await loadModels() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7)).help("Muat ulang daftar model")
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7)).help("Settings 9router")
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider().background(Color(white: 0.2))

            // Model picker
            HStack(spacing: 6) {
                Text("Model:").font(.system(size: 11)).foregroundColor(Color(white: 0.6))
                if aiSettings.availableModels.isEmpty {
                    TextField("ketik nama model…", text: $aiSettings.model)
                        .font(.system(size: 12)).textFieldStyle(.roundedBorder)
                } else {
                    Picker("", selection: $aiSettings.model) {
                        ForEach(aiSettings.availableModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .pickerStyle(.menu).font(.system(size: 12))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)

            Toggle("Sertakan file aktif sebagai konteks", isOn: $aiSettings.includeActiveFile)
                .font(.system(size: 11)).foregroundColor(Color(white: 0.7))
                .padding(.horizontal, 12).padding(.bottom, 8)

            if !aiSettings.isConfigured {
                Text("Belum dikonfigurasi: isi Base URL 9router (IP Tailscale laptop, contoh http://100.64.0.5:20128/v1) + API Key di Settings.")
                    .font(.system(size: 11)).foregroundColor(.orange)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }

            Divider().background(Color(white: 0.2))

            // Messages
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if messages.isEmpty {
                        Text("Tanya apa saja soal kode kamu.\nContoh: “jelaskan file ini”, “buatkan fungsi sorting”, “cari bug di file ini”.")
                            .font(.system(size: 12)).foregroundColor(Color(white: 0.55))
                            .padding(.top, 8)
                    }
                    ForEach(messages) { m in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.role == "user" ? "Kamu" : "AI")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(m.role == "user" ? .blue : .yellow)
                            Text(m.text)
                                .font(.system(size: 13))
                                .foregroundColor(.white)
                                .textSelection(.enabled)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(m.role == "user" ? Color(hex: 0x2D2D2D) : Color(hex: 0x252526))
                        .cornerRadius(8)
                    }
                    if isLoading {
                        ProgressView().padding(.top, 4)
                    }
                    if let err = errorText {
                        Text(err).font(.system(size: 12)).foregroundColor(.red).padding(.top, 4)
                    }
                }
                .padding(12)
            }

            // Last-assistant actions
            if let lastAI = messages.last(where: { $0.role == "assistant" }) {
                HStack(spacing: 8) {
                    Button("Apply ke editor") {
                        NotificationCenter.default.post(
                            name: .applyAIToEditor,
                            object: nil,
                            userInfo: ["text": lastAI.text])
                    }
                    .font(.system(size: 12, weight: .semibold))
                    Button("Copy") {
                        UIPasteboard.general.string = lastAI.text
                    }
                    .font(.system(size: 12))
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                Divider().background(Color(white: 0.2))
            }

            // Input
            HStack(spacing: 8) {
                TextField("Tanya AI… (Enter untuk kirim)", text: $input, onCommit: send)
                    .font(.system(size: 13))
                    .textFieldStyle(.roundedBorder)
                    .disabled(isLoading)
                Button(action: send) {
                    Image(systemName: "paperplane.fill").font(.system(size: 14))
                }
                .buttonStyle(.plain).foregroundColor(.blue)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
            .padding(10)
        }
        .frame(width: 320)
        .background(Color(hex: 0x252526))
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(aiSettings) }
        .task { await loadModels() }
    }

    private func loadModels() async {
        guard aiSettings.isConfigured else { return }
        do {
            let models = try await NineRouterService.fetchModels(settings: aiSettings)
            await MainActor.run {
                aiSettings.availableModels = models
                if aiSettings.model.isEmpty, let first = models.first {
                    aiSettings.model = first
                }
            }
        } catch {
            // Non-fatal: user can still type a model name manually.
            await MainActor.run { errorText = "Gagal memuat model: \(error.localizedDescription)" }
        }
    }

    private func send() {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isLoading else { return }
        guard !aiSettings.model.isEmpty else {
            errorText = "Isi dulu nama model di atas (atau muat daftar model dari 9router)."
            return
        }
        input = ""
        errorText = nil
        messages.append(ChatEntry(role: "user", text: prompt))
        isLoading = true

        var apiMessages: [NineRouterService.ChatMessage] = [
            .init(role: "system", content: "Kamu adalah AI coding assistant di CodePad (VS Code clone iPad). Jawab ringkas, dalam Bahasa Indonesia. Kalau diminta kode, berikan hanya kode yang diminta tanpa penjelasan berlebih kecuali diminta.")
        ]
        if aiSettings.includeActiveFile, let tab = fileStore.activeTab {
            apiMessages.append(.init(role: "user", content:
                "Konteks file aktif (\(tab.file.name), bahasa \(tab.language)):\n```\(tab.language)\n\(tab.content)\n```"))
        }
        apiMessages.append(.init(role: "user", content: prompt))

        Task {
            do {
                let reply = try await NineRouterService.chat(
                    settings: aiSettings, model: aiSettings.model, messages: apiMessages)
                await MainActor.run {
                    messages.append(ChatEntry(role: "assistant", text: reply))
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    errorText = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
}

extension Notification.Name {
    static let applyAIToEditor = Notification.Name("CodePad.applyAIToEditor")
}
