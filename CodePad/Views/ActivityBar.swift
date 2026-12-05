import SwiftUI

/// VS Code Activity Bar — 48pt wide, #333333, vertical SF Symbol icons.
/// v0.1 scope (28 Nov): Explorer, Search, Source Control, AI.
/// Extensions TIDAK ada di v0.1 — pindah ke roadmap berikutnya. Ikonnya disisakan
/// abu-abu non-aktif bertuliskan "Soon", tanpa sistem extension sama sekali.
enum ActivityItem: String, CaseIterable, Identifiable {
    case explorer, search, sourceControl, ai, extensions, outline
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .explorer: return "folder"
        case .search: return "magnifyingglass"
        case .sourceControl: return "arrow.triangle.branch"
        case .ai: return "sparkles"
        case .extensions: return "square.stack.3d.up"
        case .outline: return "list.bullet"
        }
    }
    var label: String {
        switch self {
        case .explorer: return "Explorer"
        case .search: return "Search"
        case .sourceControl: return "Source Control"
        case .ai: return "AI Agent"
        case .extensions: return "Extensions"
        case .outline: return "Outline"
        }
    }
}

struct ActivityBar: View {
    @Binding var selected: ActivityItem
    @ObservedObject private var editorSettings = EditorSettings.shared
    var onAISelected: () -> Void = {}

    var body: some View {
        VStack(spacing: 4) {
            ForEach(ActivityItem.allCases) { item in
                Button {
                    if item == .ai {
                        onAISelected()
                    } else {
                        selected = item
                    }
                } label: {
                    ZStack(alignment: .leading) {
                        if selected == item && item != .ai {
                            Rectangle()
                                .fill(Color.white)
                                .frame(width: 2, height: 48)
                        }
                        Image(systemName: item.icon)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundColor(selected == item ? .white : Color(white: 0.6))
                            .frame(width: 48, height: 48)
                    }
                }
                .buttonStyle(.plain)
                .help(item.label)
            }
            // v1.0: Extensions adalah item Activity Bar biasa (panel
            // ExtensionsView) — ikonnya ikut loop ForEach di atas.
            Spacer()
            Button {
                // Settings — opens the Settings sheet via notification.
                NotificationCenter.default.post(name: .openSettings, object: nil)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 20))
                    .foregroundColor(Color(white: 0.6))
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .frame(width: 48)
        .background(editorSettings.uiTheme.activityBackground)
    }
}

extension Notification.Name {
    static let openSettings = Notification.Name("CodePad.openSettings")
    static let openCommandPalette = Notification.Name("CodePad.openCommandPalette")
    static let toggleTerminal = Notification.Name("CodePad.toggleTerminal")
}

extension Color {
    /// VS Code Dark+ palette helper. Usage: Color(hex: 0x1E1E1E)
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: alpha)
    }
}
