import SwiftUI

/// Command Palette — Cmd+P (VS Code style). Search openable files by name,
/// plus a few built-in commands. Presented as a centered overlay in ContentView.
struct CommandPalette: View {
    @EnvironmentObject private var fileStore: FileStore
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var selectedIndex = 0

    private var allFiles: [FileItem] {
        func flatten(_ items: [FileItem]) -> [FileItem] {
            items.flatMap { item in
                item.isDirectory ? flatten(item.children ?? []) : [item]
            }
        }
        return flatten(fileStore.rootItems)
    }

    private var filteredFiles: [FileItem] {
        guard !query.isEmpty else { return allFiles }
        return allFiles.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Color(white: 0.6))
                TextField("Ketik nama file atau perintah…", text: $query)
                    .font(.system(size: 14))
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                Button { isPresented = false } label: {
                    Image(systemName: "xmark").foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            Divider().background(Color(white: 0.2))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(filteredFiles.prefix(20).enumerated()), id: \.element.id) { idx, file in
                        Button {
                            fileStore.openFile(file)
                            isPresented = false
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: file.iconName).font(.system(size: 12)).foregroundColor(.blue)
                                Text(file.name).font(.system(size: 13)).foregroundColor(.white)
                                Spacer()
                                Text(file.url.deletingLastPathComponent().lastPathComponent)
                                    .font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(idx == selectedIndex ? Color(hex: 0x37373D) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Divider().background(Color(white: 0.2))
                    commandRow(title: "Simpan file aktif (Cmd+S)") {
                        fileStore.saveActiveTab(); isPresented = false
                    }
                    commandRow(title: "Buka Settings 9router (Cmd+,)") {
                        NotificationCenter.default.post(name: .openSettings, object: nil)
                        isPresented = false
                    }
                    commandRow(title: "Toggle Terminal — Coming Soon (v0.2)") {
                        NotificationCenter.default.post(name: .toggleTerminal, object: nil)
                        isPresented = false
                    }
                    if filteredFiles.isEmpty {
                        Text("Tidak ada file yang cocok.")
                            .font(.system(size: 12)).foregroundColor(Color(white: 0.55)).padding(12)
                    }
                }
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 560)
        .background(Color(hex: 0x252526))
        .cornerRadius(10)
        .shadow(radius: 24)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(white: 0.25), lineWidth: 1))
    }

    private func commandRow(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: "chevron.right").font(.system(size: 11)).foregroundColor(Color(white: 0.5))
                Text(title).font(.system(size: 13)).foregroundColor(.white)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
