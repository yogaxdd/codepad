import SwiftUI

/// Sheet Rename File (v1.8, F2) — ganti nama file aktif.
/// Memakai FileStore.renameItem yang sudah ada (tab terbuka ikut
/// pindah URL, isi + status dirty dipertahankan, nama yang sudah ada
/// ditolak lewat lastError). Sheet kecil ini hanya UI-nya.
struct RenameFileView: View {
    let currentName: String
    var onRename: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newName: String
    @FocusState private var fieldFocused: Bool

    init(currentName: String, onRename: @escaping (String) -> Void) {
        self.currentName = currentName
        self.onRename = onRename
        self._newName = State(initialValue: currentName)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Text("Ganti nama \(currentName)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                TextField("Nama baru", text: $newName)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .padding(10)
                    .background(Color(white: 0.15))
                    .cornerRadius(8)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($fieldFocused)
                    .onSubmit { submit() }
                Text("Tab yang terbuka ikut pindah ke nama baru — isi dan status belum-tersimpan dipertahankan.")
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(16)
            .navigationTitle("Rename File")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Rename") { submit() }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || newName == currentName)
                }
            }
            .onAppear { fieldFocused = true }
        }
    }

    private func submit() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentName else { return }
        onRename(trimmed)
        dismiss()
    }
}

extension Notification.Name {
    /// Buka sheet Rename untuk file aktif (v1.8, F2): EditorView yang
    /// mendengarkan dan menampilkan RenameFileView. Didefinisikan
    /// sekali di sini.
    static let showRenameFile = Notification.Name("CodePad.showRenameFile")
}
