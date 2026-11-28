import SwiftUI
import UIKit

/// Panel Extensions (v1.0) — daftar 4 built-in extension yang benar-benar
/// jalan. BUKAN Marketplace VS Code: tidak ada install/download dari luar,
/// semua extension bawaan dan langsung aktif lewat toggle.
/// Koordinator me-wire view ini ke ActivityBar + Sidebar (lihat wiring
/// di laporan builder).
struct ExtensionsView: View {
    @ObservedObject private var settings = ExtensionSettings.shared
    @State private var showingTodo = false
    @State private var copiedSnippetID: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("4 extension bawaan — tanpa Marketplace, semua langsung jalan di iPad.")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.55))
                    .padding(.horizontal, 12)
                    .padding(.top, 10)

                themePackCard
                snippetPackCard
                wordCountCard
                todoCard
            }
            .padding(.bottom, 12)
        }
        .sheet(isPresented: $showingTodo) {
            TodoView()
        }
    }

    // MARK: - Theme Pack

    private var themePackCard: some View {
        extensionCard(
            icon: "paintpalette",
            name: "Theme Pack",
            description: "4 tema editor: Dark, Light, Monokai, Solarized Dark. Tema tersimpan dan diterapkan ke Monaco.",
            isEnabled: $settings.themePackEnabled
        ) {
            if settings.themePackEnabled {
                Picker("Tema", selection: $settings.themeId) {
                    Text("Dark").tag("vs-dark")
                    Text("Light").tag("vs")
                    Text("Monokai").tag("monokai")
                    Text("Solarized Dark").tag("solarized-dark")
                }
                .pickerStyle(.segmented)
                .padding(.top, 4)
                // Tema diterapkan Monaco lewat EditorSettings.shared —
                // sinkronkan supaya picker ini dan Settings sepakat.
                .onChange(of: settings.themeId) { _, newValue in
                    EditorSettings.shared.themeId = newValue
                }
            } else {
                Text("Mati — tema kembali ke Dark (vs-dark).")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.55))
            }
        }
    }

    // MARK: - Snippet Pack

    private var snippetPackCard: some View {
        extensionCard(
            icon: "text.badge.plus",
            name: "Snippet Pack",
            description: "\(SnippetService.all.count) snippet siap pakai (Swift, JavaScript, Python, HTML, Markdown, JSON). Tap snippet untuk menyalin & menyisipkan ke editor.",
            isEnabled: $settings.snippetPackEnabled
        ) {
            if settings.snippetPackEnabled {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(SnippetService.all) { snippet in
                        Button { insertSnippet(snippet) } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(snippet.name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text(snippet.language)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 5).padding(.vertical, 2)
                                            .background(Color(hex: 0x0E639C))
                                            .cornerRadius(4)
                                    }
                                    Text(snippet.preview)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(Color(white: 0.6))
                                        .lineLimit(1)
                                }
                                Spacer()
                                if copiedSnippetID == snippet.id {
                                    Text("Disalin")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.green)
                                } else {
                                    Image(systemName: "doc.on.clipboard")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(white: 0.55))
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().background(Color(white: 0.15))
                    }
                }
                .background(Color(hex: 0x2D2D2D))
                .cornerRadius(6)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Word Count

    private var wordCountCard: some View {
        extensionCard(
            icon: "textformat.123",
            name: "Word Count",
            description: "Hitung kata, baris, dan karakter file aktif — tampil di Status Bar (kanan bawah).",
            isEnabled: $settings.wordCountEnabled
        ) {
            if settings.wordCountEnabled {
                // Contoh langsung dari fungsi yang sama dipakai StatusBar.
                let demo = ExtensionSettings.wordCounts(for: "Halo, dunia!\nBaris kedua.")
                Text("Contoh: \(demo.lines) baris, \(demo.words) kata, \(demo.characters) karakter.")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.6))
            }
        }
    }

    // MARK: - TODO Highlighter

    private var todoCard: some View {
        extensionCard(
            icon: "checklist",
            name: "TODO Highlighter",
            description: "Daftar semua TODO dan FIXME di folder aktif, dikelompokkan per file. Tap hasil untuk membuka file di barisnya.",
            isEnabled: $settings.todoEnabled
        ) {
            if settings.todoEnabled {
                Button("Lihat TODO") { showingTodo = true }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color(hex: 0x0E639C))
                    .cornerRadius(6)
                    .buttonStyle(.plain)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Helpers

    /// Kartu satu extension: ikon + nama + deskripsi + toggle Enable/Disable.
    private func extensionCard<Content: View>(
        icon: String, name: String, description: String,
        isEnabled: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(isEnabled.wrappedValue ? .blue : Color(white: 0.45))
                    .frame(width: 24)
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Toggle("", isOn: isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .scaleEffect(0.8)
            }
            Text(description)
                .font(.system(size: 12))
                .foregroundColor(Color(white: 0.65))
            content()
        }
        .padding(10)
        .background(Color(hex: 0x2D2D2D))
        .cornerRadius(8)
        .padding(.horizontal, 12)
        .opacity(isEnabled.wrappedValue ? 1.0 : 0.75)
    }

    /// Tap snippet: salin ke clipboard + beri tahu editor lewat notification.
    /// Koordinator me-wire "CodePad.insertSnippet" ke Monaco (insert di cursor).
    private func insertSnippet(_ snippet: Snippet) {
        UIPasteboard.general.string = snippet.code
        NotificationCenter.default.post(
            name: .insertSnippet,
            object: nil,
            userInfo: ["text": snippet.code])
        copiedSnippetID = snippet.id
        // Label "Disalin" kembali normal setelah 1,5 detik.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedSnippetID == snippet.id { copiedSnippetID = nil }
        }
    }
}

extension Notification.Name {
    /// Snippet dipilih di Extensions — userInfo ["text": String].
    /// Koordinator me-wire ini ke Monaco (sisipkan di cursor).
    static let insertSnippet = Notification.Name("CodePad.insertSnippet")
}
