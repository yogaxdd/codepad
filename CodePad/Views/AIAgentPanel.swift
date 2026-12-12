import SwiftUI
import UniformTypeIdentifiers

/// AI Agent panel (right side, toggle via sparkles icon).
/// Talks to 9router via its OpenAI-compatible /v1/chat/completions endpoint.
/// v0.3 redesign ala Antigravity: chat di atas, empty state sapaan,
/// input bar di BAWAH dengan tombol + dan tombol kirim, model picker
/// (hanya 6 model GPT) di bawah input. v1.0: jawaban AI di-streaming
/// (SSE) dengan fallback otomatis ke non-streaming kalau streaming
/// gagal total; riwayat chat tersimpan di UserDefaults (maks 50 pesan);
/// tombol + membuka picker file untuk @-mention (maks 3 file).
/// "Apply ke editor" inserts the last assistant reply into Monaco at the
/// cursor (via NotificationCenter -> ContentView).
struct ChatEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let role: String // "user" | "assistant" | "system"
    let text: String

    init(id: UUID = UUID(), role: String, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

struct AIAgentPanel: View {
    @EnvironmentObject private var fileStore: FileStore
    @EnvironmentObject private var aiSettings: AISettings
    @ObservedObject private var editorSettings = EditorSettings.shared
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
    // v1.7 — riwayat chat sebagai SESI (bukan lagi satu percakapan
    // datar v1.0): bisa dipilih ulang, rename, pin, hapus. Dimuat
    // sekali saat panel pertama muncul, disimpan ke UserDefaults
    // setiap kali messages / sesi berubah.
    @State private var sessions: [ChatSession] = []
    @State private var currentSessionID: UUID?
    @State private var didLoadHistory = false
    @State private var showSessions = false
    // v1.0 D13 — @-mention file: file yang dilampirkan ke pesan berikutnya.
    @State private var attachedFiles: [FileItem] = []
    @State private var showFilePicker = false
    @State private var fileFilter = ""
    // v1.8 — perintah "/" (slash commands): daftar perintah yang
    // muncul saat input diawali "/"; tap/Enter = kirim prompt lengkap.
    @State private var slashSelectedIndex = 0
    // v1.9 — Agent Mode: log aktivitas (AI membaca file / menjalankan
    // perintah, tampil di bawah pesan), kartu persetujuan [RUN:] yang
    // menunggu Izinkan/Tolak, dan state loop yang tertunda.
    @State private var agentLog: [String] = []
    @State private var pendingRuns: [PendingRun] = []
    @State private var agentLoop: AgentLoopState?

    /// Perintah "/" (v1.8): kata kunci, deskripsi, dan prompt lengkap
    /// yang dikirim (prompt selalu menyertakan file aktif sebagai
    /// konteks kalau toggle "Sertakan file aktif" ON — sama seperti
    /// pesan biasa).
    private static let slashCommands: [(command: String, description: String, prompt: String)] = [
        ("/fix", "Perbaiki bug di file ini", "Perbaiki bug di file ini. Kalau ada yang diubah, kembalikan SELURUH isi file baru dalam SATU blok kode."),
        ("/explain", "Jelaskan file ini", "Jelaskan file ini: apa fungsinya, bagaimana alurnya, dan bagian mana yang penting."),
        ("/test", "Buatkan unit test untuk file ini", "Buatkan unit test untuk file ini dalam SATU blok kode berisi seluruh isi file test baru."),
        ("/doc", "Buatkan dokumentasi untuk file ini", "Buatkan dokumentasi untuk file ini (fungsi, parameter, contoh pemakaian) dalam Bahasa Indonesia."),
        ("/refactor", "Refactor file ini supaya lebih rapi", "Refactor file ini supaya lebih rapi dan mudah dibaca tanpa mengubah perilakunya. Kembalikan SELURUH isi file baru dalam SATU blok kode."),
        ("/optimize", "Optimalkan performa file ini", "Optimalkan performa file ini. Kembalikan SELURUH isi file baru dalam SATU blok kode kalau ada yang diubah."),
    ]

    /// Sapaan berdasarkan jam (v1.8) — empty state tidak lagi
    /// "Welcome back" generik.
    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 4..<11: return "Selamat pagi"
        case 11..<15: return "Selamat siang"
        case 15..<19: return "Selamat sore"
        default: return "Selamat malam"
        }
    }

    /// Perintah "/" yang cocok dengan ketikan setelah "/" (v1.8).
    /// Kosong kalau input tidak diawali "/" atau sedang loading.
    private var slashSuggestions: [(command: String, description: String, prompt: String)] {
        guard input.hasPrefix("/"), !isLoading else { return [] }
        let typed = String(input.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty { return Self.slashCommands }
        return Self.slashCommands.filter {
            $0.command.localizedCaseInsensitiveContains("/" + typed)
                || $0.description.localizedCaseInsensitiveContains(typed)
        }
    }

    /// UserDefaults key riwayat chat (hanya role + text, TIDAK ada API key
    /// dan TIDAK ada system prompt di sini).
    private static let historyKey = "codepad.ai.history"
    /// Riwayat dipotong ke 50 pesan terakhir supaya UserDefaults tetap kecil.
    private static let maxHistoryMessages = 50
    /// Maksimal file yang bisa dilampirkan (@-mention) dalam satu pesan.
    private static let maxAttachedFiles = 3
    /// Batas isi file lampiran yang dikirim sebagai konteks (karakter).
    private static let maxAttachedFileChars = 100_000

    private let suggestions = ["Jelaskan file ini", "Cari bug di file ini", "Buatkan fungsi sorting"]

    /// Satu permintaan [RUN:] yang menunggu Izinkan/Tolak (v1.9).
    /// `kind` menyimpan payload yang akan dijalankan (kode Python/JS
    /// atau perintah shell) — dipisah dari `command` (teks asli untuk
    /// tampilan) supaya eksekusi tidak perlu parse ulang.
    private struct PendingRun: Identifiable {
        let id = UUID()
        let command: String
        let kind: AgentMode.RunKind

        var kindLabel: String {
            switch kind {
            case .readOnly: return "Baca saja"
            case .python: return "Python (iPad)"
            case .js: return "JavaScript (iPad)"
            case .remote: return "Remote (VPS)"
            }
        }
    }

    /// State loop agent yang sedang menunggu keputusan Izinkan/Tolak
    /// (v1.9). Disimpan supaya loop bisa dilanjutkan setelah user
    /// memutuskan — tanpa ini, output perintah yang sudah disetujui
    /// dan konteks percakapan hilang begitu kartu muncul.
    private struct AgentLoopState {
        var apiMessages: [NineRouterService.ChatMessage]
        var roundsUsed: Int
        var collectedOutputs: [String]
        var targetTabID: UUID?
        var targetTabContent: String?
        var targetTabURL: URL?
        var targetTabName: String?
    }

    /// Header panel AI (v1.8: diekstrak dari body — body terlalu besar
    /// untuk type-checker; pelajaran v1.4.2).
    @ViewBuilder private var headerBar: some View {
        HStack {
            Image(systemName: "sparkles").foregroundColor(.yellow)
            Text("AI AGENT").font(.system(size: 11)).foregroundColor(Color(white: 0.75)).tracking(0.5)
            Spacer()
            // v1.7 — Riwayat Chat: sheet daftar sesi (pilih / rename /
            // pin / hapus). Sebelumnya riwayat hanya satu percakapan
            // datar yang hilang begitu New Chat ditekan.
            Button { showSessions = true } label: {
                Image(systemName: "list.bullet").font(.system(size: 12))
            }
            .buttonStyle(.plain).foregroundColor(Color(white: 0.7)).help("Riwayat chat — pilih, rename, pin, hapus percakapan")
            // v1.7 — New Chat: buat sesi baru (sesi lama tetap
            // tersimpan di Riwayat, tidak terhapus seperti v1.0).
            Button {
                startNewSession()
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 12))
            }
            .buttonStyle(.plain).foregroundColor(Color(white: 0.7)).help("New Chat — mulai percakapan baru")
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
    }

    /// Pesan / empty state (v1.8: diekstrak dari body — body terlalu besar
    /// untuk type-checker; pelajaran v1.4.2).
    @ViewBuilder private var messagesSection: some View {
        if messages.isEmpty {
            VStack(spacing: 16) {
                Spacer()
                Image(systemName: "sparkles")
                    .font(.system(size: 36)).foregroundColor(Color(white: 0.25))
                Text("\(greeting), Yoga. Mau lanjut apa hari ini?")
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
                                .background(editorSettings.uiTheme.inputBackground)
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
                        .background(m.role == "user" ? editorSettings.uiTheme.inputBackground : editorSettings.uiTheme.panelBackground)
                        .cornerRadius(8)
                    }
                    if isLoading {
                        // v1.7 — animasi mengetik (tiga titik berdenyut)
                        // ala Antigravity/LuminaCode, bukan ProgressView
                        // polos. TimelineView = tanpa Timer manual.
                        HStack(spacing: 6) {
                            Text("AI sedang mengetik")
                                .font(.system(size: 12))
                                .foregroundColor(Color(white: 0.6))
                            TypingDotsView()
                        }
                        .padding(.top, 4)
                    }
                    // v1.9 — Agent Mode: log aktivitas (AI membaca file /
                    // menjalankan perintah) — teks kecil abu, bukan
                    // bubble pesan (tidak ikut terkirim ke model).
                    if !agentLog.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(agentLog.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Color(white: 0.55))
                            }
                        }
                        .padding(.top, 4)
                    }
                    // v1.9 — kartu persetujuan [RUN:] yang menunggu
                    // Izinkan/Tolak. Perintah BELUM dijalankan saat kartu
                    // ini tampil.
                    ForEach(pendingRuns) { pending in
                        agentRunCard(pending)
                    }
                    if let err = errorText {
                        Text(err).font(.system(size: 12)).foregroundColor(.red).padding(.top, 4)
                    }
                }
                .padding(12)
            }
        }
    }

    /// Kartu persetujuan [RUN:] (v1.9) — muncul SEBELUM perintah
    /// dijalankan. Izinkan = jalankan + kirim output ke model;
    /// Tolak = beri tahu model perintah itu ditolak, lanjut tanpa itu.
    @ViewBuilder private func agentRunCard(_ pending: PendingRun) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "terminal").font(.system(size: 11)).foregroundColor(.yellow)
                Text("AI mau menjalankan perintah (\(pending.kindLabel))")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
            }
            Text(pending.command)
                .font(.system(size: 12, design: .monospaced)).foregroundColor(.white)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                Button("Izinkan") { decideRun(pending, allow: true) }
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(.green)
                Button("Tolak") { decideRun(pending, allow: false) }
                    .font(.system(size: 12)).foregroundColor(.red)
                Spacer()
                Text("Output dikirim balik ke AI.")
                    .font(.system(size: 11)).foregroundColor(Color(white: 0.55))
            }
        }
        .padding(10)
        .background(Color.yellow.opacity(0.12))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.yellow.opacity(0.4), lineWidth: 1))
    }

    /// Tombol Apply/Copy/Diff jawaban terakhir (v1.8: diekstrak dari body — body terlalu besar
    /// untuk type-checker; pelajaran v1.4.2).
    @ViewBuilder private var lastAssistantActions: some View {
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
    }

    /// Composer: chip lampiran + / commands + input + model picker (v1.8: diekstrak dari body — body terlalu besar
    /// untuk type-checker; pelajaran v1.4.2).
    @ViewBuilder private var composerSection: some View {
        VStack(spacing: 8) {
            // v1.0 D13 — chip file yang dilampirkan (@-mention), di
            // atas composer. X menghapus lampiran itu dari pesan.
            if !attachedFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(attachedFiles) { f in
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text").font(.system(size: 10))
                                Text(f.name).font(.system(size: 11)).lineLimit(1)
                                Button {
                                    attachedFiles.removeAll { $0.url == f.url }
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.plain)
                                .help("Hapus lampiran \(f.name)")
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.blue.opacity(0.25))
                            .cornerRadius(10)
                        }
                    }
                }
            }
            // v1.8 — daftar perintah "/" di atas composer. Tap =
            // kirim prompt lengkap perintah itu (teks setelah perintah
            // ikut ditambahkan). Enter = jalankan perintah pertama.
            if !slashSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(slashSuggestions.enumerated()), id: \.element.command) { idx, cmd in
                        Button { runSlashCommand(cmd) } label: {
                            HStack(spacing: 8) {
                                Text(cmd.command)
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundColor(.yellow)
                                Text(cmd.description)
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(white: 0.8))
                                Spacer()
                                if idx == 0 {
                                    Text("Enter ↵")
                                        .font(.system(size: 10))
                                        .foregroundColor(Color(white: 0.45))
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(idx == slashSelectedIndex ? Color(white: 0.15) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoading)
                    }
                }
                .background(editorSettings.uiTheme.inputBackground)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(white: 0.2), lineWidth: 1))
            }
            HStack(spacing: 8) {
                // v1.0 D13 — tombol + membuka sheet picker file dari
                // folder aktif (bukan lagi menyisipkan "@" mentah).
                // Nonaktif kalau sudah 3 file terlampir.
                Button { showFilePicker = true } label: {
                    Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundColor(Color(white: 0.7))
                .disabled(attachedFiles.count >= Self.maxAttachedFiles)
                .help(attachedFiles.count >= Self.maxAttachedFiles
                      ? "Maksimal \(Self.maxAttachedFiles) file terlampir"
                      : "Lampirkan file (@-mention)")
                TextField("Ask anything, @ to mention, / for actions", text: $input, onCommit: handleComposerSubmit)
                    .font(.system(size: 13))
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .disabled(isLoading)
                Button(action: handleComposerSubmit) {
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
            .background(editorSettings.uiTheme.inputBackground)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(white: 0.2), lineWidth: 1))

            // Model picker (v1.7: label "Model" ditambah supaya jelas
            // model apa yang aktif — picker sudah di bawah dekat input
            // sejak v0.3, ala Antigravity/LuminaCode).
            HStack(spacing: 4) {
                Text("Model")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.5))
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
                    .background(editorSettings.uiTheme.inputBackground)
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
        .padding(10)
    }

    /// Toggle AI di atas pesan (v1.9: diekstrak dari body — body terlalu
    /// besar untuk type-checker; pelajaran v1.4.2).
    @ViewBuilder private var aiTogglesSection: some View {
        Toggle("Sertakan file aktif sebagai konteks", isOn: $aiSettings.includeActiveFile)
            .font(.system(size: 11)).foregroundColor(Color(white: 0.7))
            .padding(.horizontal, 12).padding(.vertical, 8)

        // v1.7 — Auto-apply: jawaban AI yang berisi file utuh langsung
        // diterapkan ke file aktif (tanpa buka sheet Diff dulu), plus
        // banner "Urungkan" + garis hijau di editor. Default OFF.
        Toggle("Auto-apply — terapkan perubahan AI langsung", isOn: $aiSettings.autoApply)
            .font(.system(size: 11)).foregroundColor(Color(white: 0.7))
            .padding(.horizontal, 12).padding(.vertical, 8)
        if aiSettings.autoApply {
            Text("ON: perubahan AI langsung masuk ke file aktif. Kalau kamu pindah tab atau mengedit file saat AI membalas, auto-apply dibatalkan supaya file yang salah tidak tertimpa — pakai \"Lihat Diff\" manual.")
                .font(.system(size: 11)).foregroundColor(.green)
                .padding(.horizontal, 12).padding(.bottom, 8)
        }

        // v1.9 — Agent Mode ala opencode (port LuminaCode v2.7): AI
        // melihat struktur folder, bisa [READ:] file dan [RUN:]
        // perintah. Default OFF (chat biasa v1.7/v1.8).
        Toggle("Agent Mode — AI bisa baca file & jalankan perintah", isOn: $aiSettings.agentMode)
            .font(.system(size: 11)).foregroundColor(Color(white: 0.7))
            .padding(.horizontal, 12).padding(.vertical, 8)
        if aiSettings.agentMode {
            Text("ON: AI melihat struktur folder project dan bisa [READ:] file (maks 5 file/ronde) serta [RUN:] perintah — perintah baca saja (ls, pwd, cat) langsung jalan; Python/JS/Remote minta Izinkan/Tolak dulu; perintah berbahaya (rm, format, curl) ditolak otomatis. Maks 3 ronde per pesan.")
                .font(.system(size: 11)).foregroundColor(.green)
                .padding(.horizontal, 12).padding(.bottom, 8)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerBar
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider().background(Color(white: 0.2))

            aiTogglesSection

            if !aiSettings.isConfigured {
                Text("Belum dikonfigurasi: isi Base URL 9router (IP Tailscale laptop, contoh http://100.64.0.5:20128/v1) + API Key di Settings.")
                    .font(.system(size: 11)).foregroundColor(.orange)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }

            Divider().background(Color(white: 0.2))

            // Messages / empty state (Antigravity style)
            messagesSection
            // Last-assistant actions
            lastAssistantActions
            // Composer (Antigravity style): input bar di bawah.
            composerSection
        }
        .frame(width: 320)
        .background(editorSettings.uiTheme.panelBackground)
        // v1.8 — drag & drop file dari Explorer (atau Files app) ke
        // panel AI: file teks jadi lampiran (@-mention). Lihat
        // attachDroppedFile untuk aturan (maks 3, tanpa folder/gambar).
        .onDrop(of: [.fileURL], delegate: FileDropDelegate { url in
            DispatchQueue.main.async { self.attachDroppedFile(url) }
        })
        // v1.0 D11 — muat riwayat sekali saat panel pertama muncul.
        // .task di sini, bukan di init View (init bisa dipanggil ulang
        // oleh SwiftUI dan menimpa percakapan yang sedang berjalan).
        .task {
            if !didLoadHistory {
                didLoadHistory = true
                loadSessions()
            }
        }
        // v1.7 — simpan sesi setiap kali messages berubah: setelah user
        // kirim, setelah AI balas (termasuk tiap delta streaming),
        // dan setelah New Chat / ganti sesi.
        .onChange(of: messages) { _, _ in saveSessions() }
        // v1.7 — sheet daftar sesi riwayat chat.
        .sheet(isPresented: $showSessions) {
            ChatSessionsView(
                sessions: sessions,
                currentSessionID: currentSessionID,
                onSelect: { switchToSession($0) },
                onNew: { startNewSession() },
                onRename: { renameSession($0, to: $1) },
                onTogglePin: { togglePinSession($0) },
                onDelete: { deleteSession($0) }
            )
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(aiSettings) }
        // v1.0 D13 — sheet picker file untuk @-mention.
        .sheet(isPresented: $showFilePicker) {
            FileMentionPicker(
                files: flattenedTextFiles(),
                filter: $fileFilter,
                maxFiles: Self.maxAttachedFiles,
                attachedCount: attachedFiles.count,
                onPick: { item in
                    if !attachedFiles.contains(where: { $0.url == item.url })
                        && attachedFiles.count < Self.maxAttachedFiles {
                        attachedFiles.append(item)
                    }
                    showFilePicker = false
                }
            )
        }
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

    // MARK: - v1.7: riwayat chat sebagai sesi (Rename / Pin / Hapus)

    private static let sessionsKey = "codepad.ai.sessions"
    private static let activeSessionKey = "codepad.ai.activeSession"
    private static let maxSessions = 20

    /// Urutan sesi: yang di-pin dulu, lalu yang terbaru di-update.
    private func sortSessions(_ a: ChatSession, _ b: ChatSession) -> Bool {
        if a.isPinned != b.isPinned { return a.isPinned }
        return a.updatedAt > b.updatedAt
    }

    /// Muat sesi-sesi tersimpan. Migrasi sekali dari riwayat datar lama
    /// (key "codepad.ai.history" v1.0): isinya jadi satu sesi berjudul
    /// dari pesan user pertamanya, lalu key lama dihapus supaya tidak
    /// dimigrasi dua kali. Data rusak / belum ada = mulai sesi baru.
    private func loadSessions() {
        if let data = UserDefaults.standard.data(forKey: Self.sessionsKey),
           let saved = try? JSONDecoder().decode([ChatSession].self, from: data),
           !saved.isEmpty {
            sessions = saved
        } else if let data = UserDefaults.standard.data(forKey: Self.historyKey),
                  let old = try? JSONDecoder().decode([ChatEntry].self, from: data),
                  !old.isEmpty {
            sessions = [ChatSession(title: ChatSession.defaultTitle(from: old), messages: old)]
            UserDefaults.standard.removeObject(forKey: Self.historyKey)
            saveSessions()
        }
        // Pilih sesi aktif: yang terakhir dipakai, atau yang terbaru.
        if let idString = UserDefaults.standard.string(forKey: Self.activeSessionKey),
           let id = UUID(uuidString: idString),
           sessions.contains(where: { $0.id == id }) {
            currentSessionID = id
        } else {
            currentSessionID = sessions.sorted(by: sortSessions).first?.id
        }
        if let id = currentSessionID,
           let session = sessions.first(where: { $0.id == id }) {
            messages = session.messages
        } else {
            startNewSession()
        }
    }

    /// Simpan semua sesi (maks 20, pin dipertahankan, yang terlama
    /// dibuang) + id sesi aktif. Dipanggil setiap kali messages berubah
    /// dan setiap kali sesi diubah (rename/pin/hapus/ganti). Hanya role
    /// + text yang tersimpan — tanpa API key, tanpa system prompt.
    private func saveSessions() {
        var list = sessions
        // Sinkronkan isi sesi aktif dari messages yang sedang tampil.
        if let id = currentSessionID,
           let idx = list.firstIndex(where: { $0.id == id }) {
            list[idx].messages = Array(messages.suffix(Self.maxHistoryMessages))
            list[idx].updatedAt = Date()
            if list[idx].title == "Percakapan baru" {
                list[idx].title = ChatSession.defaultTitle(from: messages)
            }
        }
        // Buang sesi kosong yang bukan sesi aktif, lalu potong ke 20.
        list = list.filter { !$0.messages.isEmpty || $0.id == currentSessionID }
        list.sort(by: sortSessions)
        if list.count > Self.maxSessions {
            list = Array(list.prefix(Self.maxSessions))
        }
        sessions = list
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: Self.sessionsKey)
        }
        if let id = currentSessionID {
            UserDefaults.standard.set(id.uuidString, forKey: Self.activeSessionKey)
        }
    }

    /// New Chat: buat sesi baru (kosong) dan jadikan aktif. Sesi lama
    /// tetap tersimpan di Riwayat (tidak terhapus seperti v1.0).
    private func startNewSession() {
        let session = ChatSession(title: "Percakapan baru")
        sessions.insert(session, at: 0)
        currentSessionID = session.id
        messages = []
        errorText = nil
        attachedFiles = []
        saveSessions()
    }

    private func switchToSession(_ session: ChatSession) {
        currentSessionID = session.id
        messages = session.messages
        errorText = nil
        attachedFiles = []
        showSessions = false
        saveSessions()
    }

    private func renameSession(_ session: ChatSession, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[idx].title = trimmed
            saveSessions()
        }
    }

    private func togglePinSession(_ session: ChatSession) {
        if let idx = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[idx].isPinned.toggle()
            saveSessions()
        }
    }

    private func deleteSession(_ session: ChatSession) {
        sessions.removeAll { $0.id == session.id }
        if currentSessionID == session.id {
            // Sesi aktif dihapus → pindah ke sesi terbaru, atau buat baru.
            currentSessionID = sessions.sorted(by: sortSessions).first?.id
            if let id = currentSessionID,
               let next = sessions.first(where: { $0.id == id }) {
                messages = next.messages
            } else {
                startNewSession()
                return
            }
        }
        saveSessions()
    }

    // MARK: - v1.7: Auto-apply AI

    /// Terapkan blok kode jawaban AI ke file aktif — HANYA kalau tab
    /// masih sama seperti saat pesan dikirim DAN isi file tidak berubah
    /// selama AI membalas. Kalau tidak, batalkan dengan pesan jujur
    /// (user bisa pakai "Lihat Diff" manual). Dipanggil setelah AI
    /// selesai membalas (streaming maupun fallback non-streaming).
    private func maybeAutoApply(reply: String, tabID: UUID?, oldContent: String?,
                                url: URL?, fileName: String?) {
        guard aiSettings.autoApply else { return }
        guard let tabID, let oldContent, let url, let fileName else { return }
        guard let newContent = DiffService.extractLargestCodeBlock(from: reply) else { return }
        guard fileStore.activeTabID == tabID,
              let tab = fileStore.activeTab, tab.file.url == url else {
            errorText = "Auto-apply dibatalkan: kamu pindah tab saat AI membalas — pakai \"Lihat Diff\" untuk menerapkan manual."
            return
        }
        guard tab.content == oldContent else {
            errorText = "Auto-apply dibatalkan: file berubah saat AI membalas — pakai \"Lihat Diff\" untuk menerapkan manual."
            return
        }
        guard let applied = fileStore.applyAIContent(newContent, source: "Auto-apply") else { return }
        NotificationCenter.default.post(name: .aiChangedLines, object: nil, userInfo: [
            "added": applied.addedLines, "addedCount": applied.addedCount,
            "removedCount": applied.removedCount, "fileName": fileName, "fileURL": url])
    }

    // MARK: - v1.9: Agent Mode ala opencode

    /// Tambah satu baris ke log aktivitas agent (maks 50 baris, yang
    /// lama dibuang — log hanya tampilan, tidak ikut terkirim ke model).
    private func logAgent(_ line: String) {
        agentLog.append(line)
        if agentLog.count > 50 { agentLog.removeFirst(agentLog.count - 50) }
    }

    /// Setelah AI selesai membalas: Agent Mode ON → jalankan loop
    /// [READ:]/[RUN:]; OFF → langsung coba auto-apply (v1.7).
    /// Dipanggil dari dua tempat (streaming selesai + fallback
    /// non-streaming) supaya tidak ada jalur yang lupa.
    private func finishReply(reply: String, apiMessages: [NineRouterService.ChatMessage],
                             targetTabID: UUID?, targetTabContent: String?,
                             targetTabURL: URL?, targetTabName: String?) {
        if aiSettings.agentMode {
            Task {
                await runAgentLoop(reply: reply, apiMessages: apiMessages, roundsUsed: 0,
                                   targetTabID: targetTabID, targetTabContent: targetTabContent,
                                   targetTabURL: targetTabURL, targetTabName: targetTabName)
            }
        } else {
            maybeAutoApply(reply: reply, tabID: targetTabID, oldContent: targetTabContent,
                           url: targetTabURL, fileName: targetTabName)
        }
    }

    /// Satu ronde loop agent: dari jawaban AI terakhir, proses [READ:]
    /// (auto) + [RUN:] (baca saja auto, sisanya minta izin). Kalau ada
    /// [RUN:] yang butuh izin, loop BERHENTI di sini dan state disimpan
    /// di `agentLoop` — dilanjutkan decideRun/resumeAgentLoopIfReady.
    /// Kalau tidak ada yang perlu dilanjutkan, loop selesai dan
    /// auto-apply (v1.7) dicoba untuk jawaban terakhir.
    /// Follow-up ke model memakai chat() non-streaming (bukan streaming):
    /// jawaban lanjutan biasanya pendek dan tidak perlu delta per kata;
    /// satu panggilan utuh juga lebih mudah di-retry kalau gagal.
    private func runAgentLoop(reply: String, apiMessages: [NineRouterService.ChatMessage],
                              roundsUsed: Int, targetTabID: UUID?, targetTabContent: String?,
                              targetTabURL: URL?, targetTabName: String?) async {
        var msgs = apiMessages
        msgs.append(.init(role: "assistant", content: reply))
        var currentReply = reply
        var rounds = roundsUsed
        while rounds < AgentMode.maxRounds {
            rounds += 1
            // --- [READ:] — auto, tanpa persetujuan (baca file aman).
            let reads = AgentMode.extractReads(from: currentReply)
            var readContext = ""
            var readNotes: [String] = []
            for path in reads.prefix(AgentMode.maxReadsPerRound) {
                guard let url = AgentMode.resolveReadPath(path, rootURL: fileStore.rootURL) else {
                    readNotes.append("READ ditolak (di luar project): \(path)")
                    continue
                }
                guard let content = AgentMode.readTextFile(at: url) else {
                    readNotes.append("READ gagal dibaca (bukan file teks?): \(path)")
                    continue
                }
                await MainActor.run { logAgent("AI membaca \(path)") }
                readContext += "\n\nIsi file \(path):\n```\n\(content)\n```"
            }
            if reads.count > AgentMode.maxReadsPerRound {
                readNotes.append("Hanya \(AgentMode.maxReadsPerRound) file pertama yang dibaca (maks per ronde).")
            }
            // --- [RUN:] — klasifikasikan; baca saja auto, sisanya izin.
            let runs = AgentMode.extractRuns(from: currentReply)
            var runOutputs: [String] = []
            var needsApproval: [PendingRun] = []
            for cmd in runs.prefix(AgentMode.maxRunsPerRound) {
                switch AgentMode.classifyRun(cmd) {
                case .blocked(let reason):
                    runOutputs.append("Perintah DITOLAK: [RUN: \(cmd)] — \(reason)")
                    await MainActor.run { logAgent("Perintah ditolak: \(cmd)") }
                case .run(.readOnly):
                    let out = AgentMode.executeReadOnly(cmd, rootURL: fileStore.rootURL)
                    runOutputs.append("Output [RUN: \(cmd)] (auto — perintah baca saja):\n\(out)")
                    await MainActor.run { logAgent("▶ \(cmd)") }
                case .run(.python(let code)):
                    needsApproval.append(PendingRun(command: cmd, kind: .python(code)))
                case .run(.js(let code)):
                    needsApproval.append(PendingRun(command: cmd, kind: .js(code)))
                case .run(.remote(let c)):
                    if TerminalSettings.shared.isRunnerConfigured {
                        needsApproval.append(PendingRun(command: cmd, kind: .remote(c)))
                    } else {
                        runOutputs.append("Perintah tidak bisa dijalankan: [RUN: \(cmd)] — Remote Runner belum dikonfigurasi (isi Runner URL + Token di Settings → Terminal / Runner).")
                    }
                }
            }
            if runs.count > AgentMode.maxRunsPerRound {
                runOutputs.append("Hanya \(AgentMode.maxRunsPerRound) perintah pertama yang diproses (maks per ronde).")
            }
            // --- Ada yang butuh izin → PAUSE loop, simpan state.
            if !needsApproval.isEmpty {
                let collected = readNotes
                    + (readContext.isEmpty ? [] : ["Hasil [READ:]:\(readContext)"])
                    + runOutputs
                await MainActor.run {
                    pendingRuns = needsApproval
                    agentLoop = AgentLoopState(apiMessages: msgs, roundsUsed: rounds,
                                               collectedOutputs: collected,
                                               targetTabID: targetTabID,
                                               targetTabContent: targetTabContent,
                                               targetTabURL: targetTabURL,
                                               targetTabName: targetTabName)
                }
                return
            }
            // --- Tidak ada yang perlu dilanjutkan? Selesai.
            var followUp = ""
            if !readNotes.isEmpty { followUp += readNotes.joined(separator: "\n") + "\n" }
            if !readContext.isEmpty { followUp += "Hasil [READ:]:\(readContext)\n" }
            if !runOutputs.isEmpty { followUp += runOutputs.joined(separator: "\n\n") + "\n" }
            guard !followUp.isEmpty else { break }
            // Cap konteks total — kalau sudah >200 ribu karakter, isi
            // READ tidak ikut lagi (loop tetap jalan dengan catatan).
            let totalChars = msgs.reduce(0) { $0 + $1.content.count } + followUp.count
            if totalChars > AgentMode.maxContextChars {
                followUp = readNotes.joined(separator: "\n")
                    + "\n(Konteks file dipotong — batas \(AgentMode.maxContextChars) karakter tercapai.)\n"
                    + "Lanjutkan jawabanmu dengan konteks yang sudah ada."
            } else {
                followUp += "\nLanjutkan jawabanmu dengan konteks di atas. Kalau perlu membaca file lain pakai [READ: path], kalau perlu menjalankan perintah pakai [RUN: perintah]."
            }
            msgs.append(.init(role: "user", content: followUp))
            let next: String
            do {
                next = try await NineRouterService.chat(settings: aiSettings, model: aiSettings.model, messages: msgs)
            } catch {
                await MainActor.run { errorText = "Agent Mode gagal lanjut: \(error.localizedDescription)" }
                break
            }
            await MainActor.run { messages.append(ChatEntry(role: "assistant", text: next)) }
            msgs.append(.init(role: "assistant", content: next))
            currentReply = next
        }
        // Loop selesai (habis ronde / tidak ada [READ:]/[RUN:] lagi) —
        // auto-apply v1.7 dicoba untuk jawaban terakhir.
        let finalReply = currentReply
        await MainActor.run {
            maybeAutoApply(reply: finalReply, tabID: targetTabID, oldContent: targetTabContent,
                           url: targetTabURL, fileName: targetTabName)
        }
    }

    /// Izinkan / Tolak satu kartu [RUN:] (v1.9). Saat kartu terakhir
    /// diputuskan, loop dilanjutkan otomatis dengan output yang
    /// terkumpul (atau catatan penolakan).
    private func decideRun(_ pending: PendingRun, allow: Bool) {
        pendingRuns.removeAll { $0.id == pending.id }
        guard allow else {
            logAgent("Perintah ditolak: \(pending.command)")
            agentLoop?.collectedOutputs.append(
                "Perintah [RUN: \(pending.command)] DITOLAK oleh user — lanjutkan tanpa perintah itu.")
            resumeAgentLoopIfReady()
            return
        }
        let kind = pending.kind
        let command = pending.command
        Task {
            let output = await executeAgentRun(kind: kind, command: command)
            await MainActor.run {
                logAgent("▶ \(command)")
                logAgent("  ↳ \(output.prefix(300).replacingOccurrences(of: "\n", with: " "))")
                agentLoop?.collectedOutputs.append("Output [RUN: \(command)]:\n\(output)")
                resumeAgentLoopIfReady()
            }
        }
    }

    /// Lanjutkan loop kalau tidak ada lagi kartu yang menunggu.
    private func resumeAgentLoopIfReady() {
        guard pendingRuns.isEmpty, let loop = agentLoop else { return }
        agentLoop = nil
        let followUp = loop.collectedOutputs.joined(separator: "\n\n")
            + "\n\nLanjutkan jawabanmu dengan output di atas. Kalau perlu membaca file lain pakai [READ: path], kalau perlu menjalankan perintah pakai [RUN: perintah]."
        var msgs = loop.apiMessages
        msgs.append(.init(role: "user", content: followUp))
        Task {
            let next: String
            do {
                next = try await NineRouterService.chat(settings: aiSettings, model: aiSettings.model, messages: msgs)
            } catch {
                await MainActor.run { errorText = "Agent Mode gagal lanjut: \(error.localizedDescription)" }
                return
            }
            await MainActor.run { messages.append(ChatEntry(role: "assistant", text: next)) }
            await runAgentLoop(reply: next, apiMessages: msgs, roundsUsed: loop.roundsUsed,
                               targetTabID: loop.targetTabID, targetTabContent: loop.targetTabContent,
                               targetTabURL: loop.targetTabURL, targetTabName: loop.targetTabName)
        }
    }

    /// Jalankan satu [RUN:] yang sudah diizinkan (v1.9). Return output
    /// gabungan sebagai teks. Timeout ikut runner yang ada (Remote 60
    /// detik, Python 30 detik di LocalPythonRunner; JS lokal tidak
    /// punya timeout — batasan JavaScriptCore yang sudah didokumentasi
    /// sejak v1.2).
    private func executeAgentRun(kind: AgentMode.RunKind, command: String) async -> String {
        switch kind {
        case .readOnly:
            return AgentMode.executeReadOnly(command, rootURL: fileStore.rootURL)
        case .python(let code):
            LocalPythonRunner.shared.ensureLoaded()
            return await withCheckedContinuation { cont in
                LocalPythonRunner.shared.run(code: code) { lines in
                    let text = lines.map { $0.text }.joined(separator: "\n")
                    cont.resume(returning: text.isEmpty ? "(tidak ada output)" : text)
                }
            }
        case .js(let code):
            let lines = await Task.detached(priority: .userInitiated) {
                LocalJSRunner.run(code)
            }.value
            let text = lines.map { $0.text }.joined(separator: "\n")
            return text.isEmpty ? "(tidak ada output)" : text
        case .remote(let cmd):
            do {
                let result = try await RemoteRunner.runCommand(settings: TerminalSettings.shared, command: cmd)
                var out = ""
                if !result.stdout.isEmpty { out += result.stdout }
                if !result.stderr.isEmpty { out += (out.isEmpty ? "" : "\n") + result.stderr }
                out += "\n(exit code \(result.exitCode))"
                return out
            } catch {
                return "Error: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - v1.0 D13: @-mention file

    /// Flatten fileStore.rootItems secara rekursif jadi daftar file teks
    /// (bukan folder, bukan gambar) + path relatifnya dari folder aktif.
    /// Folder yang belum di-expand di Explorer punya children == nil,
    /// jadi isinya belum terlihat di sini (best-effort).
    private func flattenedTextFiles() -> [(item: FileItem, relativePath: String)] {
        var out: [(item: FileItem, relativePath: String)] = []
        func walk(_ items: [FileItem], prefix: String) {
            for it in items {
                let rel = prefix.isEmpty ? it.name : "\(prefix)/\(it.name)"
                if it.isDirectory {
                    walk(it.children ?? [], prefix: rel)
                } else if !it.isImage {
                    out.append((it, rel))
                }
            }
        }
        walk(fileStore.rootItems, prefix: "")
        return out
    }

    /// Bahasa untuk pagar kode ``` konteks file — pemetaan sama seperti
    /// EditorTab.language, tapi dari FileItem langsung.
    private func language(for item: FileItem) -> String {
        switch item.fileExtension {
        case "swift": return "swift"
        case "js", "jsx": return "javascript"
        case "ts", "tsx": return "typescript"
        case "json": return "json"
        case "html", "htm": return "html"
        case "css": return "css"
        case "py": return "python"
        case "md", "markdown": return "markdown"
        case "sh": return "shell"
        case "xml": return "xml"
        case "yaml", "yml": return "yaml"
        case "c": return "c"
        case "cpp", "cc", "hpp": return "cpp"
        default: return "plaintext"
        }
    }

    /// Baca isi file teks (UTF-8, fallback Latin-1 seperti FileStore).
    /// Nil kalau tidak bisa dibaca sebagai teks. Isi dipotong ke
    /// maxAttachedFileChars supaya konteks tidak membengkak.
    private func readTextContent(of item: FileItem) -> String? {
        let raw: String?
        if let content = try? String(contentsOf: item.url, encoding: .utf8) {
            raw = content
        } else if let data = try? Data(contentsOf: item.url),
                  !data.prefix(8192).contains(0),
                  let content = String(data: data, encoding: .isoLatin1) {
            raw = content
        } else {
            raw = nil
        }
        guard let content = raw else { return nil }
        if content.count > Self.maxAttachedFileChars {
            return String(content.prefix(Self.maxAttachedFileChars))
                + "\n…(dipotong, file terlalu besar)"
        }
        return content
    }

    /// Cari token "@nama-file" di input yang cocok PERSIS dengan nama file
    /// di folder aktif. Best-effort: token yang tidak cocok diabaikan
    /// begitu saja (tidak crash, tidak error).
    private func mentionedFiles(in prompt: String,
                                from all: [(item: FileItem, relativePath: String)]) -> [FileItem] {
        guard let regex = try? NSRegularExpression(pattern: #"@([A-Za-z0-9._\-]+)"#) else { return [] }
        let range = NSRange(prompt.startIndex..., in: prompt)
        var found: [FileItem] = []
        for m in regex.matches(in: prompt, range: range) {
            guard let r = Range(m.range(at: 1), in: prompt) else { continue }
            let token = String(prompt[r])
            if let hit = all.first(where: { $0.item.name == token })?.item,
               !found.contains(where: { $0.url == hit.url }) {
                found.append(hit)
            }
        }
        return found
    }

    // MARK: - v1.8: perintah "/" + drag & drop file

    /// Enter / tombol kirim di composer (v1.8): kalau input diawali "/"
    /// dan ada perintah yang cocok, jalankan perintah pertama (bukan
    /// kirim teks "/" mentah). Kalau tidak, kirim seperti biasa.
    private func handleComposerSubmit() {
        if let first = slashSuggestions.first {
            runSlashCommand(first)
        } else {
            send()
        }
    }

    /// Jalankan perintah "/" (v1.8): prompt lengkap perintah + sisa
    /// ketikan setelah nama perintah (mis. "/fix tolong yang baris 10").
    private func runSlashCommand(_ cmd: (command: String, description: String, prompt: String)) {
        guard !isLoading else { return }
        let typed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let rest = typed.hasPrefix(cmd.command)
            ? String(typed.dropFirst(cmd.command.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        input = rest.isEmpty ? cmd.prompt : "\(cmd.prompt) \(rest)"
        send()
    }

    /// Drag & drop file ke panel AI (v1.8): file teks jadi lampiran
    /// (@-mention) seperti tombol +. Maks 3 file, duplikat diabaikan.
    /// Folder / gambar / video ditolak dengan pesan jujur (bukan diam).
    /// DropDelegate drag & drop file ke panel AI (v1.8). Dipakai
    /// .onDrop(of:delegate:) eksplisit — bentuk trailing-closure
    /// .onDrop(of:) { ... } ambigu dengan overload delegate dan gagal
    /// compile ("trailing closure passed to parameter of type
    /// 'any DropDelegate'"). Aturan file sama seperti attachDroppedFile
    /// (maks 3 lampiran, teks saja, tanpa folder/gambar).
    private struct FileDropDelegate: DropDelegate {
        var onDropFile: (URL) -> Void

        func performDrop(info: DropInfo) -> Bool {
            guard let provider = info.itemProviders(for: [.fileURL]).first,
                  provider.canLoadObject(ofClass: NSURL.self) else { return false }
            // loadItem (bukan loadObject): completion-nya NSSecureCoding?
            // yang di-cast ke NSURL — loadObject menginfer T sebagai
            // (any NSItemProviderReading)? dan cast ke URL? gagal compile.
            _ = provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let nsurl = item as? NSURL else { return }
                let url = nsurl as URL
                DispatchQueue.main.async { self.onDropFile(url) }
            }
            return true
        }
    }

    private func attachDroppedFile(_ url: URL) {
        guard !url.hasDirectoryPath else {
            errorText = "Folder tidak bisa dilampirkan — drop file-nya langsung."
            return
        }
        let item: FileItem
        if let hit = flattenedTextFiles().first(where: { $0.item.url == url })?.item {
            item = hit
        } else {
            // File dari luar tree Explorer (mis. Files app) — terima
            // kalau berupa teks (bukan gambar/video yang sudah dikenal).
            let candidate = FileItem(url: url, name: url.lastPathComponent,
                                     isDirectory: false, children: nil)
            guard !candidate.isImage, !candidate.isVideo else {
                errorText = "Hanya file teks yang bisa dilampirkan ke AI."
                return
            }
            item = candidate
        }
        guard !attachedFiles.contains(where: { $0.url == item.url }) else { return }
        guard attachedFiles.count < Self.maxAttachedFiles else {
            errorText = "Maksimal \(Self.maxAttachedFiles) file terlampir."
            return
        }
        attachedFiles.append(item)
        errorText = nil
    }

    private func send() {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isLoading else { return }
        guard !aiSettings.model.isEmpty else {
            errorText = "Pilih dulu model di bawah."
            return
        }
        // v1.0 D13 — gabungkan file lampiran (picker) + file yang
        // disebut "@nama-file" di input. File aktif TIDAK diduplikasi:
        // konteksnya sudah dikirim terpisah di bawah (includeActiveFile).
        let allFiles = flattenedTextFiles()
        var contextFiles = attachedFiles
        for hit in mentionedFiles(in: prompt, from: allFiles)
        where !contextFiles.contains(where: { $0.url == hit.url }) {
            contextFiles.append(hit)
        }
        let activeURL = fileStore.activeTab?.file.url
        contextFiles.removeAll(where: { $0.url == activeURL })
        input = ""
        errorText = nil
        // Lampiran dikosongkan setelah pesan dikirim (bukan dipertahankan
        // untuk pesan berikutnya).
        attachedFiles = []
        // v1.7 auto-apply: tangkap tab TUJUAN saat pesan dikirim —
        // kalau user pindah tab / mengedit file saat AI membalas,
        // auto-apply dibatalkan (jangan menimpa file yang salah).
        let targetTabID = fileStore.activeTabID
        let targetTabContent = fileStore.activeTab?.content
        let targetTabURL = fileStore.activeTab?.file.url
        let targetTabName = fileStore.activeTab?.file.name
        messages.append(ChatEntry(role: "user", text: prompt))
        isLoading = true

        var apiMessages: [NineRouterService.ChatMessage] = [
            // v0.4 AI Diff — aturan format jawaban saat mengubah file:
            // SATU blok kode ``` berisi SELURUH isi file baru (lengkap,
            // dari baris pertama sampai terakhir), ringkasan singkat
            // BOLEH sebelum blok. Tanpa format ini CodePad tidak bisa
            // menghitung diff merah/hijau yang benar. Penjelasan biasa
            // (tanpa ubah file) tetap dijawab normal dengan Markdown.
            .init(role: "system", content: "Kamu adalah AI coding assistant di CodePad (VS Code clone iPad). Jawab ringkas, dalam Bahasa Indonesia. ATURAN PERUBAHAN FILE: kalau user minta mengubah, memperbaiki, atau membuat ulang isi file aktif, kembalikan SELURUH isi file baru dalam SATU blok kode ``` saja — satu blok, lengkap dari baris pertama sampai terakhir, tanpa penjelasan di dalam blok. Ringkasan singkat BOLEH ditulis sebelum blok itu. Jangan pecah jadi beberapa blok dan jangan hanya kirim potongan yang berubah. Kalau user cuma minta penjelasan atau bertanya tanpa mengubah file, jawab biasa dengan Markdown." + (aiSettings.autoApply ? " MODE AUTO-APPLY AKTIF: kalau mengubah file, kirim HANYA satu blok kode berisi isi file baru lengkap — tanpa penjelasan di luar blok, supaya perubahan bisa diterapkan otomatis." : "") + (aiSettings.agentMode ? " AGENT MODE AKTIF: kamu bisa membaca file project dan menjalankan perintah. Struktur folder project dikirim sebagai konteks. Pakai [READ: path/relatif/file] untuk membaca file (maks 5 file per jawaban, path relatif dari root project, satu per baris). Pakai [RUN: perintah] untuk menjalankan perintah: perintah baca saja (ls, pwd, cat, cd) langsung jalan; [RUN: python3 ...] jalan sebagai Python di iPad; kode JavaScript (console.log, let, const) jalan sebagai JS di iPad; perintah lain jalan di Remote Runner VPS kalau ada. JANGAN PERNAH meminta perintah rm, format, curl, wget, atau penghapusan file — perintah itu ditolak otomatis. Perintah yang mengubah file harus lewat blok kode (aturan perubahan file di atas), bukan lewat [RUN:]." : ""))
        ]
        // v0.3.1: tab gambar tidak punya konten teks — jangan kirim konteks kosong.
        if aiSettings.includeActiveFile, let tab = fileStore.activeTab, !tab.isImage {
            apiMessages.append(.init(role: "user", content:
                "Konteks file aktif (\(tab.file.name), bahasa \(tab.language)):\n```\(tab.language)\n\(tab.content)\n```"))
        }
        // v1.9 — Agent Mode: struktur folder project sebagai konteks
        // (maks 200 entri). Tanpa ini AI tidak tahu file apa saja yang
        // ada di project dan tidak bisa memakai [READ:] dengan benar.
        if aiSettings.agentMode {
            let tree = AgentMode.projectTree(rootItems: fileStore.rootItems)
            if !tree.isEmpty {
                apiMessages.append(.init(role: "user", content:
                    "Struktur folder project (\(fileStore.rootName)):\n\(tree)"))
            }
        }
        // v1.0 D13 — satu user message konteks per file lampiran yang
        // berhasil dibaca (file yang gagal dibaca dilewati diam-diam).
        for item in contextFiles {
            guard let content = readTextContent(of: item) else { continue }
            apiMessages.append(.init(role: "user", content:
                "Konteks file \(item.name):\n```\(language(for: item))\n\(content)\n```"))
        }
        apiMessages.append(.init(role: "user", content: prompt))

        Task {
            // v1.0 D12 — streaming: sisipkan dulu entri assistant kosong,
            // lalu perbarui teksnya per delta (id placeholder stabil,
            // supaya update selalu mengenai entri yang sama).
            let placeholderID = UUID()
            await MainActor.run {
                messages.append(ChatEntry(id: placeholderID, role: "assistant", text: ""))
            }
            do {
                _ = try await NineRouterService.chatStream(
                    settings: aiSettings, model: aiSettings.model, messages: apiMessages
                ) { delta in
                    // Satu Task @MainActor per delta; MainActor mengeksekusi
                    // antrean secara berurutan, jadi delta tidak tertukar.
                    Task { @MainActor in
                        if let idx = messages.firstIndex(where: { $0.id == placeholderID }) {
                            messages[idx] = ChatEntry(id: placeholderID, role: "assistant",
                                                      text: messages[idx].text + delta)
                        }
                    }
                }
                await MainActor.run { isLoading = false }
                // v1.7 — streaming selesai: coba auto-apply (kalau ON).
                // v1.9 — Agent Mode ON: jalankan loop [READ:]/[RUN:].
                let streamedReply = await MainActor.run {
                    messages.first(where: { $0.id == placeholderID })?.text ?? ""
                }
                finishReply(reply: streamedReply, apiMessages: apiMessages,
                            targetTabID: targetTabID, targetTabContent: targetTabContent,
                            targetTabURL: targetTabURL, targetTabName: targetTabName)
            } catch {
                // Barrier: MainActor.run di sini baru jalan setelah semua
                // update delta yang sudah di-enqueue selesai, jadi teks
                // parsial yang dibaca di bawah sudah final.
                let partial = await MainActor.run {
                    messages.first(where: { $0.id == placeholderID })?.text ?? ""
                }
                if !partial.isEmpty {
                    // Streaming sempat jalan lalu putus di tengah — simpan
                    // hasil parsial, jangan dibuang; beri tahu user.
                    await MainActor.run {
                        errorText = "Streaming terputus, jawaban mungkin tidak lengkap: \(error.localizedDescription)"
                        isLoading = false
                    }
                } else {
                    // Streaming gagal total sebelum ada delta (server tidak
                    // mendukung stream / HTTP error / SSE tak ter-parse) —
                    // FALLBACK ke chat() non-streaming yang sudah jalan.
                    await MainActor.run {
                        messages.removeAll(where: { $0.id == placeholderID })
                    }
                    do {
                        let reply = try await NineRouterService.chat(
                            settings: aiSettings, model: aiSettings.model, messages: apiMessages)
                        await MainActor.run {
                            messages.append(ChatEntry(role: "assistant", text: reply))
                            isLoading = false
                        }
                        // v1.7 — fallback non-streaming selesai: coba auto-apply.
                        // v1.9 — Agent Mode ON: jalankan loop [READ:]/[RUN:].
                        finishReply(reply: reply, apiMessages: apiMessages,
                                    targetTabID: targetTabID, targetTabContent: targetTabContent,
                                    targetTabURL: targetTabURL, targetTabName: targetTabName)
                    } catch {
                        await MainActor.run {
                            errorText = error.localizedDescription
                            isLoading = false
                        }
                    }
                }
            }
        }
    }
}

/// Animasi mengetik (v1.7) — tiga titik berdenyut saat AI membalas.
/// TimelineView = tanpa Timer manual; fase bergeser tiap 0,45 detik.
private struct TypingDotsView: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { context in
            let phase = Int(context.date.timeIntervalSinceReferenceDate / 0.45) % 3
            HStack(spacing: 3) {
                ForEach(0..<3) { i in
                    Circle()
                        .fill(Color(white: 0.7))
                        .frame(width: 6, height: 6)
                        .opacity(i <= phase ? 1.0 : 0.25)
                }
            }
        }
    }
}

/// v1.0 D13 — sheet picker file untuk @-mention: daftar file teks dari
/// folder aktif (nama + path relatif), TextField untuk filter nama,
/// tap file = lampirkan (maks 3) lalu tutup sheet.
private struct FileMentionPicker: View {
    let files: [(item: FileItem, relativePath: String)]
    @Binding var filter: String
    let maxFiles: Int
    let attachedCount: Int
    let onPick: (FileItem) -> Void
    @Environment(\.dismiss) private var dismiss

    private var filtered: [(item: FileItem, relativePath: String)] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return files }
        return files.filter {
            $0.item.name.localizedCaseInsensitiveContains(q)
                || $0.relativePath.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                TextField("Filter nama file…", text: $filter)
                    .font(.system(size: 14))
                    .padding(10)
                    .background(Color(white: 0.15))
                    .cornerRadius(8)
                    .padding(12)
                if files.isEmpty {
                    Text("Tidak ada file teks di folder aktif.")
                        .font(.system(size: 13))
                        .foregroundColor(.gray)
                        .padding()
                    Spacer()
                } else if filtered.isEmpty {
                    Text("Tidak ada file yang cocok dengan “\(filter)”.")
                        .font(.system(size: 13))
                        .foregroundColor(.gray)
                        .padding()
                    Spacer()
                } else {
                    List {
                        ForEach(filtered, id: \.item.id) { entry in
                            Button { onPick(entry.item) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: entry.item.iconName)
                                        // v1.6: warna ikon per tipe file.
                                        .foregroundColor(entry.item.iconColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.item.name)
                                            .font(.system(size: 14))
                                        Text(entry.relativePath)
                                            .font(.system(size: 11))
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .disabled(attachedCount >= maxFiles)
                        }
                    }
                    .listStyle(.plain)
                }
                Text(attachedCount >= maxFiles
                     ? "Maksimal \(maxFiles) file sudah terlampir."
                     : "\(attachedCount)/\(maxFiles) file terlampir.")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
                    .padding(.bottom, 12)
            }
            .navigationTitle("Lampirkan file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
            }
        }
    }
}

extension Notification.Name {
    static let applyAIToEditor = Notification.Name("CodePad.applyAIToEditor")
}
