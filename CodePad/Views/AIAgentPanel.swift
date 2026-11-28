import SwiftUI

/// AI Agent panel (right side, toggle via sparkles icon).
/// Talks to 9router via its OpenAI-compatible /v1/chat/completions endpoint.
/// v0.3 redesign ala Antigravity: chat di atas, empty state sapaan,
/// input bar di BAWAH dengan tombol + dan tombol kirim, model picker
/// (hanya 6 model GPT) di bawah input. v0.1–v0.2: NON-STREAMING only.
/// "Apply ke editor" inserts the last assistant reply into Monaco at the
/// cursor (via NotificationCenter -> ContentView).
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
    // v0.4 AI Diff: sheet + isi yang di-diff (ditangkap saat tombol ditekan).
    @State private var showDiff = false
    @State private var diffOldText = ""
    @State private var diffNewText = ""
    @State private var diffFileName = ""

    private let suggestions = ["Jelaskan file ini", "Cari bug di file ini", "Buatkan fungsi sorting"]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: "sparkles").foregroundColor(.yellow)
                Text("AI AGENT").font(.system(size: 11)).foregroundColor(Color(white: 0.75)).tracking(0.5)
                Spacer()
                Button { Task { await verifyConnection() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7)).help("Verifikasi koneksi 9router")
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7)).help("Settings 9router")
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider().background(Color(white: 0.2))

            Toggle("Sertakan file aktif sebagai konteks", isOn: $aiSettings.includeActiveFile)
                .font(.system(size: 11)).foregroundColor(Color(white: 0.7))
                .padding(.horizontal, 12).padding(.vertical, 8)

            if !aiSettings.isConfigured {
                Text("Belum dikonfigurasi: isi Base URL 9router (IP Tailscale laptop, contoh http://100.64.0.5:20128/v1) + API Key di Settings.")
                    .font(.system(size: 11)).foregroundColor(.orange)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }

            Divider().background(Color(white: 0.2))

            // Messages / empty state (Antigravity style)
            if messages.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "sparkles")
                        .font(.system(size: 36)).foregroundColor(Color(white: 0.25))
                    Text("Welcome back, Yoga. Where should we pick up?")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    VStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { s in
                            Button {
                                input = s
                                send()
                            } label: {
                                Text(s)
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(white: 0.8))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Color(hex: 0x2D2D2D))
                                    .cornerRadius(16)
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoading)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(messages) { m in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(m.role == "user" ? "Kamu" : "AI")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(m.role == "user" ? .blue : .yellow)
                                // v0.3.2: jawaban AI dirender sebagai Markdown
                                // (**tebal**, `kode`, blok ```, list) — bukan
                                // lagi teks mentah dengan tanda ** dan `.
                                if m.role == "assistant" {
                                    MarkdownView(text: m.text)
                                } else {
                                    Text(m.text)
                                        .font(.system(size: 13))
                                        .foregroundColor(.white)
                                        .textSelection(.enabled)
                                }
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
            }

            // Last-assistant actions
            if let lastAI = messages.last(where: { $0.role == "assistant" }) {
                VStack(alignment: .leading, spacing: 4) {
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
                        // v0.4 AI Diff: hanya muncul kalau jawaban AI
                        // mengandung blok kode ``` (calon isi file baru).
                        // Jalur utama untuk perubahan file; "Apply ke
                        // editor" tetap ada sebagai fallback (append ke
                        // akhir file, bukan ganti isi file).
                        if let newContent = DiffService.extractLargestCodeBlock(from: lastAI.text) {
                            Button("Lihat Diff") {
                                diffOldText = fileStore.activeTab?.content ?? ""
                                diffNewText = newContent
                                diffFileName = fileStore.activeTab?.file.name ?? ""
                                showDiff = true
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.green)
                            .disabled(fileStore.activeTab == nil || fileStore.activeTab?.isImage == true)
                            .help("Lihat perubahan AI sebagai diff merah/hijau, lalu Accept atau Revert")
                        }
                        Spacer()
                    }
                    // Tidak ada file aktif tapi ada blok kode: beri tahu
                    // kenapa tombol diff tidak bisa dipakai.
                    if DiffService.extractLargestCodeBlock(from: lastAI.text) != nil,
                       fileStore.activeTab == nil {
                        Text("Buka file dulu untuk melihat diff.")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                Divider().background(Color(white: 0.2))
            }

            // Composer (Antigravity style): input bar di bawah.
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    // Tombol + : sisipkan "@" ke input (mention belum
                    // fungsional di v0.3 — hanya placeholder, sesuai spek).
                    Button { input += "@" } label: {
                        Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                    .help("Mention (@) — belum fungsional di v0.3")
                    TextField("Ask anything, @ to mention, / for actions", text: $input, onCommit: send)
                        .font(.system(size: 13))
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .disabled(isLoading)
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.blue)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Color(hex: 0x2D2D2D))
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(white: 0.2), lineWidth: 1))

                // Model picker: nama ramah model terpilih, tap → menu 6 model GPT.
                HStack(spacing: 4) {
                    Menu {
                        ForEach(AISettings.gptModels) { m in
                            Button {
                                aiSettings.model = m.id
                            } label: {
                                Label {
                                    Text(m.displayName)
                                } icon: {
                                    if m.id == aiSettings.model {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(aiSettings.selectedModel.displayName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10))
                                .foregroundColor(Color(white: 0.6))
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Color(hex: 0x2D2D2D))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(aiSettings.model)
                        .font(.system(size: 10))
                        .foregroundColor(Color(white: 0.45))
                        .lineLimit(1)
                }
            }
            .padding(10)
        }
        .frame(width: 320)
        .background(Color(hex: 0x252526))
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(aiSettings) }
        // v0.4: sheet diff — old/new ditangkap saat tombol ditekan, jadi
        // isi yang dibandingkan tidak berubah kalau user sempat mengetik.
        .sheet(isPresented: $showDiff) {
            DiffView(fileName: diffFileName, oldText: diffOldText, newText: diffNewText)
                .environmentObject(fileStore)
        }
    }

    /// Verifikasi koneksi saja (GET /v1/models). Hasilnya disimpan sebagai
    /// info di availableModels — picker TIDAK mengikuti hasil fetch ini.
    private func verifyConnection() async {
        guard aiSettings.isConfigured else { return }
        do {
            let models = try await NineRouterService.fetchModels(settings: aiSettings)
            await MainActor.run {
                aiSettings.availableModels = models
                errorText = nil
            }
        } catch {
            await MainActor.run { errorText = "Gagal memuat model: \(error.localizedDescription)" }
        }
    }

    private func send() {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isLoading else { return }
        guard !aiSettings.model.isEmpty else {
            errorText = "Pilih dulu model di bawah."
            return
        }
        input = ""
        errorText = nil
        messages.append(ChatEntry(role: "user", text: prompt))
        isLoading = true

        var apiMessages: [NineRouterService.ChatMessage] = [
            // v0.4 AI Diff — aturan format jawaban saat mengubah file:
            // SATU blok kode ``` berisi SELURUH isi file baru (lengkap,
            // dari baris pertama sampai terakhir), ringkasan singkat
            // BOLEH sebelum blok. Tanpa format ini CodePad tidak bisa
            // menghitung diff merah/hijau yang benar. Penjelasan biasa
            // (tanpa ubah file) tetap dijawab normal dengan Markdown.
            .init(role: "system", content: "Kamu adalah AI coding assistant di CodePad (VS Code clone iPad). Jawab ringkas, dalam Bahasa Indonesia. ATURAN PERUBAHAN FILE: kalau user minta mengubah, memperbaiki, atau membuat ulang isi file aktif, kembalikan SELURUH isi file baru dalam SATU blok kode ``` saja — satu blok, lengkap dari baris pertama sampai terakhir, tanpa penjelasan di dalam blok. Ringkasan singkat BOLEH ditulis sebelum blok itu. Jangan pecah jadi beberapa blok dan jangan hanya kirim potongan yang berubah. Kalau user cuma minta penjelasan atau bertanya tanpa mengubah file, jawab biasa dengan Markdown.")
        ]
        // v0.3.1: tab gambar tidak punya konten teks — jangan kirim konteks kosong.
        if aiSettings.includeActiveFile, let tab = fileStore.activeTab, !tab.isImage {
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
