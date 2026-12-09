import SwiftUI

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
                .background(LinearGradient(colors: [Color.appTint.opacity(0.8), .appTint], startPoint: .top, endPoint: .bottom),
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

