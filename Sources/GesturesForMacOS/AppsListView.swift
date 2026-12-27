import SwiftUI

/// The sidebar: "All Apps" first, then each app that has gestures of its own.
struct AppsSidebar: View {
    let model: AppModel
    @Binding var selected: String
    let add: () -> Void
    @State private var confirmRemove: AppEntry?

    private var global: AppEntry? { model.store.app(globalAppID) }
    private var apps: [AppEntry] { model.store.apps.filter { $0.bundleID != globalAppID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 38)   // room for the window buttons

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let global { row(global) }

                    Text(L("Apps", "אפליקציות"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.top, 14)
                        .padding(.bottom, 4)

                    if apps.isEmpty {
                        Text(L("Add an app to give it gestures of its own.", "הוסף אפליקציה כדי לתת לה מחוות משלה."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(apps) { app in row(app) }

                    // Right under the list, where a new app will appear
                    Button(action: add) {
                        Label(L("Add App", "הוסף אפליקציה"), systemImage: "plus")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .overlay(Capsule().strokeBorder(Theme.current.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            .contentShape(Capsule())
                            .frame(maxWidth: .infinity)   // centered under the list
                    }
                    .buttonStyle(.plain)
                    // The darker text shade: 4.82:1 on the sidebar (the accent itself gives only 3.88:1)
                    .foregroundStyle(Theme.current.accentText)
                    .padding(.top, 4)
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 12) {
                Divider()

                ListeningRow(model: model)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
        }
        .background {
            if let bg = Theme.current.sidebarBg { bg } else { Rectangle().fill(.regularMaterial) }
        }
        .confirmationDialog(
            RemoveAppText.title(confirmRemove?.name ?? "", linked: model.store.linkedAppNames(of: confirmRemove?.bundleID ?? "")),
            isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } })
        ) {
            Button(L("Remove", "הסר"), role: .destructive) {
                if let app = confirmRemove {
                    if selected == app.bundleID { selected = globalAppID }
                    model.removeApp(app.bundleID)
                }
                confirmRemove = nil
            }
        } message: {
            if let text = RemoveAppText.message(linked: model.store.linkedAppNames(of: confirmRemove?.bundleID ?? "")) {
                Text(text)
            }
        }
    }

    private func row(_ app: AppEntry) -> some View {
        let isSelected = selected == app.bundleID
        return Button { selected = app.bundleID } label: {
            HStack(spacing: 9) {
                GroupIconView(app: app, size: 26)
                Text(app.displayName)
                    .lineLimit(1)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if model.excluded.contains(app.bundleID) {
                    Image(systemName: "nosign")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .help(L("Excluded: only its own gestures work here", "מוחרגת: רק המחוות שלה פועלות כאן"))
                        .accessibilityLabel(L("Excluded", "מוחרגת"))
                }
                if !app.mappings.isEmpty {
                    Text("\(app.mappings.count)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(L("\(app.mappings.count) gestures", "\(app.mappings.count) מחוות"))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? AnyShapeStyle(Theme.current.cardStroke.opacity(0.6)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if app.bundleID != globalAppID {
                Button(L("Remove App", "הסר אפליקציה"), systemImage: "trash", role: .destructive) { confirmRemove = app }
            }
        }
    }
}

/// The texts of the "Remove App" confirmation, shared by the sidebar and the app's own page.
/// When other apps are linked to it, they keep the gestures, and the first of them becomes the main app.
enum RemoveAppText {
    static func title(_ name: String, linked: [String]) -> String {
        linked.isEmpty
            ? L("Remove \(name) and all of its gestures?", "להסיר את \(name) ואת כל המחוות שלה?")
            : L("Remove \(name)?", "להסיר את \(name)?")
    }

    static func message(linked: [String]) -> String? {
        guard let first = linked.first else { return nil }
        if linked.count == 1 {
            return L("\(first) keeps these gestures and becomes the main app of the group.",
                     "\(first) תמשיך להשתמש במחוות האלה ותהפוך לאפליקציה הראשית בקבוצה.")
        }
        let names = linked.joined(separator: ", ")
        return L("\(names) keep these gestures. \(first) becomes the main app of the group.",
                 "\(names) ימשיכו להשתמש במחוות האלה. \(first) תהפוך לאפליקציה הראשית בקבוצה.")
    }
}
