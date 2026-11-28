import SwiftUI

/// VS Code Side Bar — 260pt, #252526. Switches content by Activity Bar item.
/// v0.1: Explorer is fully functional (local files). Search / Source Control
/// are honest placeholders, not fake working panels. Extensions TIDAK ADA
/// di v0.1 (roadmap v0.3) — tidak ada case Extensions di sini.
struct SidebarView: View {
    @EnvironmentObject private var fileStore: FileStore
    @Binding var selected: ActivityItem
    @State private var showingNewFileAlert = false
    @State private var showingNewFolderAlert = false
    @State private var showingDocumentPicker = false
    @State private var newName = ""
    @State private var expandedFolders: Set<UUID> = []
    @State private var searchText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Side Bar header — VS Code style, uppercase, 11pt.
            HStack {
                Text(selected.label.uppercased())
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(Color(white: 0.75))
                    .tracking(0.5)
                Spacer()
                if selected == .explorer {
                    // Open Folder… — ikon "folder" polos (beda dari
                    // folder.badge.plus yang dipakai buat folder baru).
                    Button { showingDocumentPicker = true } label: {
                        Image(systemName: "folder").font(.system(size: 13))
                    }
                    .help("Open Folder… — buka folder proyek dari Files")
                    Button { newName = ""; showingNewFileAlert = true } label: {
                        Image(systemName: "doc.badge.plus").font(.system(size: 13))
                    }
                    Button { newName = ""; showingNewFolderAlert = true } label: {
                        Image(systemName: "folder.badge.plus").font(.system(size: 13))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .foregroundColor(Color(white: 0.75))
            .buttonStyle(.plain)

            Divider().background(Color(white: 0.2))

            switch selected {
            case .explorer:
                explorerBody
            case .search:
                placeholder(icon: "magnifyingglass",
                            title: "Search belum tersedia di v0.1",
                            body: "Pencarian lintas file masuk roadmap v0.2. Untuk sekarang, gunakan Cmd+P untuk lompat ke file.")
            case .sourceControl:
                placeholder(icon: "arrow.triangle.branch",
                            title: "Source Control belum tersedia di v0.1",
                            body: "Git belum di v0.1. File tetap tersimpan di folder yang sedang dibuka.")
            case .ai:
                Text("Buka panel AI lewat ikon sparkles di Activity Bar.")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.6))
                    .padding()
            }
        }
        .frame(width: 260)
        .background(Color(hex: 0x252526))
        .alert("File baru", isPresented: $showingNewFileAlert) {
            TextField("nama.swift", text: $newName)
            Button("Buat") { if !newName.isEmpty { fileStore.createFile(named: newName) } }
            Button("Batal", role: .cancel) {}
        }
        .alert("Folder baru", isPresented: $showingNewFolderAlert) {
            TextField("nama-folder", text: $newName)
            Button("Buat") { if !newName.isEmpty { fileStore.createFolder(named: newName) } }
            Button("Batal", role: .cancel) {}
        }
        .sheet(isPresented: $showingDocumentPicker) {
            DocumentPicker()
                .environmentObject(fileStore)
        }
    }

    private var explorerBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Banner folder aktif (v0.2) + tombol kembali ke Documents.
            HStack(spacing: 6) {
                Image(systemName: fileStore.isExternalFolder ? "folder.fill" : "internaldrive.fill")
                    .font(.system(size: 12))
                    .foregroundColor(fileStore.isExternalFolder ? .yellow : Color(white: 0.7))
                Text(fileStore.rootName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                if fileStore.isExternalFolder {
                    Button("Close Folder") { fileStore.closeFolder() }
                        .font(.system(size: 11))
                        .foregroundColor(.blue)
                        .buttonStyle(.plain)
                        .help("Tutup folder, kembali ke Documents")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider().background(Color(white: 0.2))

            if !fileStore.isExternalFolder {
                Text("Buka folder proyek dari Files (iCloud, On My iPad, Working Copy, USB) lewat tombol Open Folder… di atas.")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.55))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                Divider().background(Color(white: 0.2))
            }
            if let err = fileStore.lastError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(filteredItems) { item in
                        ExplorerRow(item: item, depth: 0, expanded: $expandedFolders)
                    }
                    if filteredItems.isEmpty {
                        Text("Tidak ada file.")
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.55))
                            .padding()
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var filteredItems: [FileItem] {
        guard !searchText.isEmpty else { return fileStore.rootItems }
        return fileStore.rootItems.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private func placeholder(icon: String, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 28)).foregroundColor(Color(white: 0.45))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            Text(body).font(.system(size: 12)).foregroundColor(Color(white: 0.6))
        }
        .padding(16)
    }
}

private struct ExplorerRow: View {
    @EnvironmentObject private var fileStore: FileStore
    let item: FileItem
    let depth: Int
    @Binding var expanded: Set<UUID>
    @State private var showDeleteConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if item.isDirectory {
                    if expanded.contains(item.id) { expanded.remove(item.id) }
                    else { expanded.insert(item.id) }
                } else {
                    fileStore.openFile(item)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: item.isDirectory
                          ? (expanded.contains(item.id) ? "chevron.down" : "chevron.right")
                          : item.iconName)
                        .font(.system(size: 12))
                        .foregroundColor(item.isDirectory ? Color(white: 0.7) : .blue)
                        .frame(width: 16)
                    Text(item.name)
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.leading, CGFloat(8 + depth * 14))
                .padding(.vertical, 4)
                .padding(.trailing, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(role: .destructive) { showDeleteConfirm = true } label: {
                    Label("Hapus", systemImage: "trash")
                }
            }
            .alert("Hapus \(item.name)?", isPresented: $showDeleteConfirm) {
                Button("Hapus", role: .destructive) { fileStore.deleteItem(item) }
                Button("Batal", role: .cancel) {}
            }
            if item.isDirectory, expanded.contains(item.id), let kids = item.children {
                ForEach(kids) { child in
                    ExplorerRow(item: child, depth: depth + 1, expanded: $expanded)
                }
            }
        }
    }
}
