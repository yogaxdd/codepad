import SwiftUI
import UniformTypeIdentifiers

/// "Open Folder…" — UIDocumentPicker pilih folder dari Files app.
/// Cara resmi Apple di iOS: app tidak bisa browse filesystem sembarangan,
/// pengguna harus memilih folder secara manual. Picker mengembalikan
/// security-scoped URL yang diteruskan ke `FileStore.openFolder(_:)`.
///
/// Penting di iPad: UIDocumentPickerViewController yang ditampilkan
/// sebagai popover WAJIB punya sourceView/sourceRect, kalau tidak app
/// crash. Di sini picker dipaksa `.formSheet` — tampil sebagai sheet
/// tengah layar, bukan popover — jadi tidak butuh anchor dan aman di iPad.
struct DocumentPicker: UIViewControllerRepresentable {
    @EnvironmentObject private var fileStore: FileStore
    var onDismiss: (() -> Void)?

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        // iPad-safe: formSheet, bukan popover — tidak butuh sourceView.
        picker.modalPresentationStyle = .formSheet
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        // Tidak ada state yang perlu di-sync ke picker.
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(fileStore: fileStore, onDismiss: onDismiss)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let fileStore: FileStore
        let onDismiss: (() -> Void)?

        init(fileStore: FileStore, onDismiss: (() -> Void)?) {
            self.fileStore = fileStore
            self.onDismiss = onDismiss
        }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { onDismiss?(); return }
            fileStore.openFolder(url: url)
            onDismiss?()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onDismiss?()
        }
    }
}

/// "Open File…" (B6) — pilih SATU file dari Files app, bisa dari luar
/// root yang sedang dibuka. Delegate meneruskan URL security-scoped ke
/// `FileStore.openSingleFile(url:)` — akses dipertahankan selama tab-nya
/// terbuka, dilepas saat tab ditutup. Sama seperti DocumentPicker di atas,
/// picker dipaksa `.formSheet` supaya aman di iPad (tanpa sourceView).
struct SingleFilePicker: UIViewControllerRepresentable {
    @EnvironmentObject private var fileStore: FileStore
    var onDismiss: (() -> Void)?

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item])
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        // iPad-safe: formSheet, bukan popover — tidak butuh sourceView.
        picker.modalPresentationStyle = .formSheet
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        // Tidak ada state yang perlu di-sync ke picker.
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(fileStore: fileStore, onDismiss: onDismiss)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let fileStore: FileStore
        let onDismiss: (() -> Void)?

        init(fileStore: FileStore, onDismiss: (() -> Void)?) {
            self.fileStore = fileStore
            self.onDismiss = onDismiss
        }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { onDismiss?(); return }
            fileStore.openSingleFile(url: url)
            onDismiss?()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onDismiss?()
        }
    }
}
