import SwiftUI

/// Welcome page (v1.6) — empty state ala VS Code / Antigravity, tampil
/// saat TIDAK ADA tab terbuka (first launch maupun setelah tab terakhir
/// ditutup — pengganti placeholder basi "CodePad v1.3.1" di EditorView).
/// Isi: logo CodePad, tombol Open Folder / New File / Open File…,
/// daftar Recent Folders (maks 5, bisa diklik — membuka folder itu
/// beneran, sama seperti Recent di Sidebar), dan daftar shortcut.
/// Desain Dark+ (#1E1E1E).
///
/// Batasan jujur: tombol "Open Folder" mem-post `.openFolderPicker`
/// yang didengar SidebarView — kalau sedang Zen Mode (Sidebar
/// disembunyikan), DocumentPicker tidak muncul; keluar Zen dulu.
/// Dicatat di README.
struct WelcomeView: View {
    @EnvironmentObject private var fileStore: FileStore
    @ObservedObject private var editorSettings = EditorSettings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                logoSection
                actionsSection
                if !fileStore.recentFolders.isEmpty {
                    recentSection
                }
                shortcutsSection
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 36)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(editorSettings.uiTheme.editorBackground)
    }

    // MARK: - Logo

    private var logoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundColor(editorSettings.uiTheme.accentColor)
                Text("CodePad")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundColor(.white)
            }
            Text("Clone tampilan VS Code untuk iPad — SwiftUI + Monaco Editor.")
                .font(.system(size: 14))
                .foregroundColor(Color(white: 0.65))
            Text("v1.6.0 — AI Agent via 9router • Terminal • Live Server • Split Editor")
                .font(.system(size: 12))
                .foregroundColor(Color(white: 0.45))
        }
    }

    // MARK: - Tombol aksi

    private var actionsSection: some View {
        HStack(spacing: 12) {
            Button {
                NotificationCenter.default.post(name: .openFolderPicker, object: nil)
            } label: {
                Label("Open Folder", systemImage: "folder.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(editorSettings.uiTheme.accentColor)
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .help("Buka folder proyek dari Files app")
            Button {
                _ = fileStore.createUntitledFile()
            } label: {
                Label("New File", systemImage: "doc.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Color(white: 0.14))
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .help("Buat file baru (Untitled.swift) di folder aktif")
            Button {
                NotificationCenter.default.post(name: .openSingleFilePicker, object: nil)
            } label: {
                Label("Open File…", systemImage: "doc")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Color(white: 0.14))
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .help("Buka satu file dari Files app")
        }
    }

    // MARK: - Recent Folders

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RECENT FOLDERS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color(white: 0.55))
            ForEach(fileStore.recentFolders) { recent in
                Button {
                    // Sama seperti Recent di Sidebar: kalau tidak bisa
                    // dibuka (bookmark habis / folder dipindah), buka
                    // DocumentPicker supaya user pilih ulang.
                    if !fileStore.openRecentFolder(recent) {
                        NotificationCenter.default.post(name: .openFolderPicker, object: nil)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.yellow)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(recent.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(recent.path)
                                .font(.system(size: 11))
                                .foregroundColor(Color(white: 0.5))
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(white: 0.08))
                    .cornerRadius(8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Shortcut

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SHORTCUT")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color(white: 0.55))
            ForEach(shortcuts, id: \.keys) { item in
                HStack(spacing: 10) {
                    Text(item.keys)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color(white: 0.14))
                        .cornerRadius(5)
                    Text(item.label)
                        .font(.system(size: 13))
                        .foregroundColor(Color(white: 0.75))
                    Spacer()
                }
            }
        }
    }

    /// Shortcut yang BENAR-BENAR ada di CodePad (bukan daftar VS Code
    /// desktop) — Cmd+Shift+F di sini Format Document, bukan Search.
    private var shortcuts: [(keys: String, label: String)] {
        [
            ("Cmd+P", "Command Palette — cari file & perintah"),
            ("Cmd+F", "Cari di file aktif"),
            ("Cmd+G", "Go to Line — lompat ke baris"),
            ("Cmd+Shift+O", "Go to Symbol — lompat ke func/class/heading"),
            ("Cmd+Shift+F", "Format Document"),
            ("Cmd+Shift+L", "Go Live — Live Server untuk file HTML"),
            ("Cmd+Shift+R", "Run file aktif (.js / .py)"),
            ("Cmd+W", "Tutup tab aktif"),
            ("Cmd+S", "Simpan file aktif"),
            ("Cmd+,", "Settings — 9router, Editor, Terminal"),
        ]
    }
}
