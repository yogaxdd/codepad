import SwiftUI

/// Satu masalah di file aktif (v1.8, Problems panel).
/// Sumbernya dua:
/// - Diagnostics Monaco (severity "error"/"warning"/"info" dari
///   monaco.editor.getModelMarkers — hanya JS/TS/JSON/HTML/CSS yang
///   punya language service; bahasa lain = daftar kosong).
/// - Marker TODO/FIXME/XXX/HACK di komentar (severity "info",
///   dihitung EditorView dari isi file — berlaku semua bahasa).
struct ProblemItem: Identifiable, Equatable {
    let id = UUID()
    let severity: String // "error" | "warning" | "info"
    let message: String
    let line: Int
    let column: Int
    let code: String

    init(severity: String, message: String, line: Int, column: Int, code: String = "") {
        self.severity = severity
        self.message = message
        self.line = line
        self.column = column
        self.code = code
    }
}

/// Panel bawah ala VS Code (v1.8) — daftar masalah file aktif.
/// Tap baris = lompat ke baris itu di editor (revealLine).
/// Bukan placeholder: isinya diagnostics beneran dari Monaco +
/// marker TODO/FIXME. Panel kosong = "Tidak ada masalah" (jujur,
/// bukan "belum diimplementasikan").
struct ProblemsPanel: View {
    @ObservedObject private var editorSettings = EditorSettings.shared
    let problems: [ProblemItem]
    var onJumpToLine: (Int) -> Void

    private var errorCount: Int { problems.filter { $0.severity == "error" }.count }
    private var warningCount: Int { problems.filter { $0.severity == "warning" }.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 12))
                    .foregroundColor(errorCount > 0 ? .red : Color(white: 0.6))
                Text("Problems")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                if !problems.isEmpty {
                    Text("\(errorCount) error · \(warningCount) warning")
                        .font(.system(size: 11))
                        .foregroundColor(Color(white: 0.6))
                }
                Spacer()
                Text("Diagnostics Monaco (JS/TS/JSON/HTML/CSS) + TODO/FIXME")
                    .font(.system(size: 10))
                    .foregroundColor(Color(white: 0.45))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(editorSettings.uiTheme.sidebarBackground)
            Divider().background(Color(white: 0.15))
            if problems.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 12)).foregroundColor(.green)
                    Text("Tidak ada masalah di file ini.")
                        .font(.system(size: 12)).foregroundColor(Color(white: 0.6))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(problems) { problem in
                            Button { onJumpToLine(problem.line) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: icon(for: problem.severity))
                                        .font(.system(size: 11))
                                        .foregroundColor(color(for: problem.severity))
                                        .frame(width: 16)
                                    Text(problem.message)
                                        .font(.system(size: 12))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                    Spacer()
                                    if !problem.code.isEmpty {
                                        Text(problem.code)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(Color(white: 0.5))
                                    }
                                    Text("baris \(problem.line), kolom \(problem.column)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(Color(white: 0.5))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .background(editorSettings.uiTheme.panelBackground)
    }

    private func icon(for severity: String) -> String {
        switch severity {
        case "error": return "xmark.circle.fill"
        case "warning": return "exclamationmark.triangle.fill"
        default: return "info.circle.fill"
        }
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return .red
        case "warning": return .yellow
        default: return .blue
        }
    }
}

extension Notification.Name {
    /// Toggle Problems panel di EditorView (dipakai tombol di tab bar,
    /// Command Palette, dan menu View). Didefinisikan sekali di sini.
    static let toggleProblems = Notification.Name("CodePad.toggleProblems")
}
