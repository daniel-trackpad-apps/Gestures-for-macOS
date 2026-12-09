import SwiftUI

/// The look of the app. A few directions are kept here while choosing; the chosen one becomes the default.
struct Theme {
    let id: String
    let dark: Bool
    let windowBg: Color
    let sidebarBg: Color?      // nil = system material
    let cardBg: Color
    let cardStroke: Color
    let glyphBg: Color
    let ink: Color
    let accent: Color
    let serif: Bool
    var text: Color = .primary
    var textSecondary: Color = .secondary

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    /// Cream paper and brown ink, warm and calm
    static let warm = Theme(id: "warm", dark: false,
                            windowBg: hex(0xF4EDE3), sidebarBg: hex(0xEBE1D3),
                            cardBg: hex(0xFCF8F2), cardStroke: hex(0xDDCDB8),
                            glyphBg: hex(0xF0E6D8), ink: hex(0x5B3F2C),
                            accent: hex(0xA95A2A), serif: false,
                            text: hex(0x3A2A1F), textSecondary: hex(0x8C7663))

    /// Dark roasted brown with amber
    static let espresso = Theme(id: "espresso", dark: true,
                                windowBg: hex(0x231B16), sidebarBg: hex(0x1B1511),
                                cardBg: hex(0x2F251E), cardStroke: hex(0x46382D),
                                glyphBg: hex(0x3A2E25), ink: hex(0xE8B776),
                                accent: hex(0xD98B4A), serif: true)

    /// Quiet and native, like System Settings
    static let quiet = Theme(id: "quiet", dark: false,
                             windowBg: Color(nsColor: .windowBackgroundColor), sidebarBg: nil,
                             cardBg: Color(nsColor: .controlBackgroundColor), cardStroke: Color(nsColor: .separatorColor),
                             glyphBg: Color.primary.opacity(0.045), ink: Color.primary.opacity(0.75),
                             accent: hex(0x3A3A3F), serif: false)

    static let all = [warm, espresso, quiet]
    static let key = "uiTheme"
    static var current: Theme {
        let id = UserDefaults.standard.string(forKey: key) ?? "warm"
        return all.first { $0.id == id } ?? warm
    }

    func titleFont(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: serif ? .serif : .default).weight(weight)
    }
}

extension Color {
    /// The app's own accent color (from the current look), used instead of the system blue
    static var appTint: Color { Theme.current.accent }
}

extension View {
    /// Applies the look to a window or sheet
    func themed() -> some View {
        let t = Theme.current
        return self
            .tint(t.accent)
            .accentColor(t.accent)
            .foregroundStyle(t.text, t.textSecondary, t.textSecondary.opacity(0.7))
            .environment(\.colorScheme, t.dark ? .dark : .light)
    }
}
