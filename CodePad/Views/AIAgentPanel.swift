import SwiftUI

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
    // v1.0 D11 — riwayat chat: dimuat sekali saat panel pertama muncul,
    // disimpan ke UserDefaults setiap kali messages berubah.
    @State private var didLoadHistory = false
    // v1.0 D13 — @-mention file: file yang dilampirkan ke pesan berikutnya.
    @State private var attachedFiles: [FileItem] = []
    @State private var showFilePicker = false
    @State private var fileFilter = ""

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

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: "sparkles").foregroundColor(.yellow)
                Text("AI AGENT").font(.system(size: 11)).foregroundColor(Color(white: 0.75)).tracking(0.5)
                Spacer()
                // v1.0 D11 — New Chat: kosongkan riwayat (disimpan kosong
                // juga lewat onChange) dan bersihkan error + lampiran file.
                Button {
                    messages = []
                    errorText = nil
                    attachedFiles = []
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
        // v1.0 D11 — muat riwayat sekali saat panel pertama muncul.
        // .task di sini, bukan di init View (init bisa dipanggil ulang
        // oleh SwiftUI dan menimpa percakapan yang sedang berjalan).
        .task {
            if !didLoadHistory {
                didLoadHistory = true
                loadHistory()
            }
        }
        // v1.0 D11 — simpan setiap kali messages berubah: setelah user
        // kirim, setelah AI balas (termasuk tiap delta streaming),
        // dan setelah New Chat (menyimpan riwayat kosong).
        .onChange(of: messages) { _, _ in saveHistory() }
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

    // MARK: - v1.0 D11: riwayat chat (UserDefaults, maks 50 pesan)

    /// Simpan messages ke UserDefaults (JSON, 50 pesan terakhir saja).
    /// Hanya role + text yang tersimpan — tanpa API key, tanpa system prompt.
    private func saveHistory() {
        let trimmed = Array(messages.suffix(Self.maxHistoryMessages))
        if let data = try? JSONEncoder().encode(trimmed) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    /// Muat riwayat tersimpan. Data rusak / key belum ada = mulai kosong.
    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: Self.historyKey),
              let saved = try? JSONDecoder().decode([ChatEntry].self, from: data) else { return }
        messages = Array(saved.suffix(Self.maxHistoryMessages))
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
