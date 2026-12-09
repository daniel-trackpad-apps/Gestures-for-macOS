import SwiftUI

extension View {
    /// Glass card: Liquid Glass when the system supports it, otherwise a regular translucent material.
    @ViewBuilder
    func glassCard(radius: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2) && !NO_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.materialCard(shape)
        }
        #else
        self.materialCard(shape)
        #endif
    }

    func materialCard(_ shape: RoundedRectangle) -> some View {
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

/// App icon. With no path (the global entry) a globe is shown.
struct AppIconView: View {
    let path: String
    var size: CGFloat = 44

    var body: some View {
        if path.isEmpty {
            Image(systemName: "globe")
                .font(.system(size: size * 0.5, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(LinearGradient(colors: [Color(red: 1.0, green: 0.45, blue: 0.45), .appTint], startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        } else {
            // Resolve shortcuts (e.g. /Applications/Safari.app is a link), so the icon has no shortcut arrow
            Image(nsImage: NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }
}

/// The icon of an app and the apps linked to it, overlapping like a small stack of cards.
/// Takes the same space as a single icon, so the rows stay aligned.
struct GroupIconView: View {
    let app: AppEntry
    var size: CGFloat = 44

    var body: some View {
        // The app itself in front, linked apps behind it (at most 3 icons in all)
        let paths = Array(([app.path] + app.linked.map(\.path)).prefix(3).reversed())
        if paths.count < 2 {
            AppIconView(path: app.path, size: size)
        } else {
            let n = CGFloat(paths.count)
            let s = size * (paths.count == 2 ? 0.78 : 0.68)
            let step = (size - s) / (n - 1)
            ZStack(alignment: .topLeading) {
                ForEach(Array(paths.enumerated()), id: \.offset) { i, path in
                    AppIconView(path: path, size: s)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                        .offset(x: step * CGFloat(i), y: step * CGFloat(i))
                }
            }
            .frame(width: size, height: size, alignment: .topLeading)
            .environment(\.layoutDirection, .leftToRight)
            .help(([app.name] + app.linked.map(\.name)).joined(separator: ", "))
        }
    }
}

/// A small capsule showing an action name or shortcut.
struct Chip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
    }
}
