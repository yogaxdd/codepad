import Foundation
import Combine

/// Jumlah error/warning file aktif (v1.8) — ditulis EditorView saat
/// markers Monaco berubah (atau saat marker TODO dihitung ulang),
/// dibaca StatusBar (kiri) supaya angka di sana bukan lagi "0"
/// hardcoded. Singleton, seperti EditorSettings.
final class ProblemsStore: ObservableObject {
    static let shared = ProblemsStore()
    @Published var errorCount = 0
    @Published var warningCount = 0
    private init() {}

    func update(from problems: [ProblemItem]) {
        errorCount = problems.filter { $0.severity == "error" }.count
        warningCount = problems.filter { $0.severity == "warning" }.count
    }
}
