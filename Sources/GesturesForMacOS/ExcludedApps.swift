import SwiftUI

/// Apps where the gestures of "All Apps" do not run. Gestures set up for the app itself still work.
/// Kept in a file of its own, so apps.json stays readable by earlier versions.
@MainActor
@Observable
final class ExcludedAppsStore {
    private(set) var items: [LinkedApp] = []
    @ObservationIgnored private let fileURL: URL

    /// `folder` is replaced only in tests
    init(folder: URL = AppPaths.support) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("excluded-apps.json")
        items = SettingsFile.loadList(LinkedApp.self, from: fileURL).value ?? []
    }

    var ids: Set<String> { Set(items.map(\.bundleID)) }

    func contains(_ bundleID: String) -> Bool { items.contains { $0.bundleID == bundleID } }

    /// Excludes an app by its file location. Its own gestures keep working.
    @discardableResult
    func add(url: URL) -> Bool {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return false }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return add(bundleID: id, name: name, path: url.path)
    }

    @discardableResult
    func add(bundleID: String, name: String, path: String) -> Bool {
        guard !bundleID.isEmpty, bundleID != globalAppID, !contains(bundleID) else { return false }
        items.append(LinkedApp(bundleID: bundleID, name: name, path: path))
        SettingsFile.save(items, to: fileURL)
        return true
    }

    func remove(_ bundleID: String) {
        items.removeAll { $0.bundleID == bundleID }
        SettingsFile.save(items, to: fileURL)
    }
}

/// On the "All Apps" page: the apps where these gestures are off, and a button to add one.
struct ExcludedAppsStrip: View {
    let model: AppModel
    let add: () -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            Text(model.excluded.items.isEmpty
                 ? L("Works in every app", "פועל בכל האפליקציות")
                 : L("Except in", "חוץ מ־"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.vertical, 3)
            ForEach(model.excluded.items) { app in
                HStack(spacing: 5) {
                    AppIconView(path: app.path, size: 16)
                    Text(app.name).font(.callout).lineLimit(1)
                    Button { model.setExcluded(app.bundleID, false) } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(L("Turn these gestures back on in \(app.name)", "הפעל שוב את המחוות האלה ב־\(app.name)"))
                    .accessibilityLabel(L("Turn these gestures back on in \(app.name)", "הפעל שוב את המחוות האלה ב־\(app.name)"))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.current.cardBg, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.current.cardStroke, lineWidth: 0.75))
            }
            Button(action: add) {
                Label(L("Exclude App", "החרג אפליקציה"), systemImage: "minus.circle").font(.callout)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.current.accentText)
            .padding(.vertical, 3)
            .help(L("Choose an app where these gestures won't work", "בחר אפליקציה שהמחוות האלה לא יפעלו בה"))
        }
    }
}

/// Places items one after the other, and continues on a new line when there is no room.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, f) in zip(subviews, rows(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}
