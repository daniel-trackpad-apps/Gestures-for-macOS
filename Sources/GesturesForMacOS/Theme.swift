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
    /// A darker shade of the accent, only for small text in the accent color (nil = the accent itself)
    var accentTextShade: Color? = nil
    /// Warnings and error messages in small text (for example a failed recording)
    var warning: Color = Color(red: 0.64, green: 0.27, blue: 0.0)
    /// "Working" status dot (a graphic, so 3:1 is enough): 3F7D3A gives 3.86:1 on the warm sidebar, 4.99:1 on white
    var success: Color = Color(red: 0.247, green: 0.490, blue: 0.227)

    /// Small text in the accent color. Contrast (WCAG 2.1, for text under 18pt the minimum is 4.5:1):
    /// warm: 944E22 on the sidebar EBE1D3 = 4.82, on the window F4EDE3 = 5.36, on a card FCF8F2 = 5.89,
    /// in the "Also macOS" tag (accent at 10% over a card) = 5.12. The accent itself (A95A2A) gives only
    /// 3.88 / 4.32 / 4.75 / 4.17, so it stays for fills and white-on-accent buttons (5.02) only.
    /// espresso: D98B4A on 1B1511 = 6.66, on 2F251E = 5.51, in the tag = 4.70. quiet: 3A3A3F on white = 11.3.
    var accentText: Color { accentTextShade ?? accent }

    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    /// Cream paper and brown ink, warm and calm
    static let warm = Theme(id: "warm", dark: false,
                            windowBg: hex(0xF4EDE3), sidebarBg: hex(0xEBE1D3),
                            cardBg: hex(0xFCF8F2), cardStroke: hex(0xDDCDB8),
                            glyphBg: hex(0xF0E6D8), ink: hex(0x5B3F2C),
                            accent: hex(0xA95A2A), serif: false,
                            text: hex(0x3A2A1F), textSecondary: hex(0x6F5B4B),
                            // 9A4A00: 5.92 on a card, 5.39 on the window, 4.84 on the sidebar (systemOrange was 2.08 on a card)
                            accentTextShade: hex(0x944E22), warning: hex(0x9A4A00))

    /// Dark roasted brown with amber
    static let espresso = Theme(id: "espresso", dark: true,
                                windowBg: hex(0x231B16), sidebarBg: hex(0x1B1511),
                                cardBg: hex(0x2F251E), cardStroke: hex(0x46382D),
                                glyphBg: hex(0x3A2E25), ink: hex(0xE8B776),
                                accent: hex(0xD98B4A), serif: true,
                                // F0A35E: 7.20 on a card 2F251E, 8.15 on the window 231B16
                                warning: hex(0xF0A35E),
                                // 7BC67B: 8.78:1 on the sidebar 1B1511
                                success: hex(0x7BC67B))

    /// Quiet and native, like System Settings
    static let quiet = Theme(id: "quiet", dark: false,
                             windowBg: Color(nsColor: .windowBackgroundColor), sidebarBg: nil,
                             cardBg: Color(nsColor: .controlBackgroundColor), cardStroke: Color(nsColor: .separatorColor),
                             glyphBg: Color.primary.opacity(0.045), ink: Color.primary.opacity(0.75),
                             accent: hex(0x3A3A3F), serif: false,
                             // A34400: 6.21 on white, 5.25 on ECECEC
                             warning: hex(0xA34400))

    static let all = [warm, espresso, quiet]
    static let key = "uiTheme"
    /// Read once: the look does not change while the app runs
    static let current: Theme = {
        let id = UserDefaults.standard.string(forKey: key) ?? "warm"
        return all.first { $0.id == id } ?? warm
    }()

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
            .preferredColorScheme(t.dark ? .dark : .light)   // also the window, its alerts and menus
    }
}

extension View {
    /// The one card look of the app: the gesture cards, the action cards and every box share it.
    func card(selected: Bool = false, hovering: Bool = false, radius: CGFloat = 14) -> some View {
        let t = Theme.current
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background {
                shape.fill(t.cardBg)
                    .overlay(shape.fill(t.accent.opacity(selected ? 0.07 : 0)))
                    .shadow(color: t.ink.opacity(hovering ? 0.13 : 0.05), radius: hovering ? 10 : 3, y: hovering ? 5 : 1)
            }
            .overlay(shape.strokeBorder(selected ? t.accent : t.cardStroke.opacity(hovering ? 1 : 0.85),
                                        lineWidth: selected ? 1.5 : 0.75))
            .contentShape(shape)
    }
}

/// Buttons in the app's own look, the same in every window
struct WarmButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, prominent: prominent)
    }

    private struct StyledLabel: View {
        let configuration: Configuration
        let prominent: Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size

        var body: some View {
            let t = Theme.current
            let large = size == .large
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(.system(size: large ? 13.5 : 12.5, weight: prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? Color.white : t.text)
                .padding(.horizontal, large ? 18 : 12)
                .padding(.vertical, large ? 7 : 5)
                .background(prominent ? t.accent : t.cardBg, in: shape)
                .overlay(shape.strokeBorder(prominent ? Color.clear : t.cardStroke, lineWidth: 0.75))
                .shadow(color: t.ink.opacity(prominent ? 0.2 : 0.06), radius: 1.5, y: 1)
                .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
                .contentShape(shape)
        }
    }
}

extension ButtonStyle where Self == WarmButtonStyle {
    static var warm: WarmButtonStyle { WarmButtonStyle() }
    static var warmProminent: WarmButtonStyle { WarmButtonStyle(prominent: true) }
}
