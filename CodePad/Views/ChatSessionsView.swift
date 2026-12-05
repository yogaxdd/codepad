import SwiftUI

/// Daftar sesi riwayat chat AI (v1.7) — sheet dari panel AI.
/// Sesi yang di-pin selalu di atas; tiap sesi bisa di-rename, di-pin/
/// unpin, dan dihapus. Tap sesi = buka percakapan itu di panel.
struct ChatSessionsView: View {
    let sessions: [ChatSession]
    let currentSessionID: UUID?
    let onSelect: (ChatSession) -> Void
    let onNew: () -> Void
    let onRename: (ChatSession, String) -> Void
    let onTogglePin: (ChatSession) -> Void
    let onDelete: (ChatSession) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var renameSession: ChatSession?
    @State private var renameText = ""
    @State private var deleteSession: ChatSession?

    private var sorted: [ChatSession] {
        sessions.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return $0.updatedAt > $1.updatedAt
        }
    }

    var body: some View {
        NavigationView {
            List {
                if sorted.isEmpty {
                    Text("Belum ada percakapan.")
                        .font(.system(size: 13))
                        .foregroundColor(.gray)
                }
                ForEach(sorted) { session in
                    Button { onSelect(session) } label: {
                        HStack(spacing: 10) {
                            if session.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.yellow)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.title)
                                    .font(.system(size: 14, weight: session.id == currentSessionID ? .semibold : .regular))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text("\(session.messages.count) pesan · \(relativeDate(session.updatedAt))")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(white: 0.55))
                            }
                            Spacer()
                            if session.id == currentSessionID {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.green)
                            }
                        }
                    }
                    .contextMenu {
                        Button {
                            renameText = session.title
                            renameSession = session
                        } label: { Label("Rename", systemImage: "pencil") }
                        Button {
                            onTogglePin(session)
                        } label: {
                            Label(session.isPinned ? "Unpin" : "Pin",
                                  systemImage: session.isPinned ? "pin.slash" : "pin")
                        }
                        Button(role: .destructive) {
                            deleteSession = session
                        } label: { Label("Hapus", systemImage: "trash") }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Riwayat Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onNew()
                        dismiss()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .help("Percakapan baru")
                }
            }
            .alert("Rename percakapan", isPresented: Binding(
                get: { renameSession != nil },
                set: { if !$0 { renameSession = nil } }
            )) {
                TextField("Judul percakapan", text: $renameText)
                Button("Simpan") {
                    if let session = renameSession {
                        onRename(session, renameText)
                    }
                    renameSession = nil
                }
                Button("Batal", role: .cancel) { renameSession = nil }
            } message: {
                Text("Judul kosong tidak disimpan.")
            }
            .alert("Hapus percakapan?", isPresented: Binding(
                get: { deleteSession != nil },
                set: { if !$0 { deleteSession = nil } }
            )) {
                Button("Hapus", role: .destructive) {
                    if let session = deleteSession {
                        onDelete(session)
                    }
                    deleteSession = nil
                }
                Button("Batal", role: .cancel) { deleteSession = nil }
            } message: {
                Text("Percakapan \"\(deleteSession?.title ?? "")\" akan dihapus permanen.")
            }
        }
    }

    private func relativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
