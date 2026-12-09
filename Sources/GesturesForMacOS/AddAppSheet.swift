import SwiftUI
import UniformTypeIdentifiers

struct AddAppSheet: View {
    let model: AppModel
    /// When set, the chosen app is linked to this app's group instead of being added on its own
    var linkTo: String? = nil
    let onAdded: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    /// An app with gestures of its own, waiting for confirmation before joining the group
    @State private var pendingReplace: URL?

    private var group: AppEntry? { linkTo.flatMap { model.store.app($0) } }

    private func isCandidate(_ id: String) -> Bool {
        if let group { return !group.covers(id) && id != globalAppID }
        return !model.store.isListed(id)
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter {
                $0.activationPolicy == .regular
                && $0.bundleIdentifier != Bundle.main.bundleIdentifier
                && $0.bundleURL != nil
                && isCandidate($0.bundleIdentifier ?? "")
            }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let group {
                Text(L("Add an App That Works Like \(group.name)", "הוספת אפליקציה שתפעל כמו \(group.name)")).font(.title2.bold())
                Text(L("It will use all of \(group.name)'s gestures. Any change you make later applies to both.",
                       "היא תשתמש בכל המחוות של \(group.name). כל שינוי שתעשה בהמשך יחול על שתיהן."))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("Add App", "הוספת אפליקציה")).font(.title2.bold())
            }

            Button { browse() } label: {
                Label(L("Choose from Installed Apps", "בחירה מתוך האפליקציות המותקנות"), systemImage: "folder")
            }
            .controlSize(.large)

            Text(L("Or pick a currently running app", "או אפליקציות פתוחות עכשיו")).font(.headline).padding(.top, 4)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(runningApps, id: \.processIdentifier) { app in
                        Button { add(app) } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: app.icon ?? NSImage())
                                    .resizable()
                                    .frame(width: 32, height: 32)
                                Text(app.localizedName ?? "—")
                                Spacer()
                                Image(systemName: "plus.circle").foregroundStyle(.tint)
                            }
                            .padding(8)
                            .softTile(selected: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(minHeight: 200)

            HStack {
                Spacer()
                Button(L("Cancel", "ביטול")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: 440, height: 480)
        .confirmationDialog(
            L("This app has gestures of its own", "לאפליקציה הזו יש מחוות משלה"),
            isPresented: Binding(get: { pendingReplace != nil }, set: { if !$0 { pendingReplace = nil } })
        ) {
            Button(L("Replace with the Group's Gestures", "החלף במחוות של הקבוצה"), role: .destructive) { confirmReplace() }
            Button(L("Cancel", "ביטול"), role: .cancel) { pendingReplace = nil }
        } message: {
            Text(L("Its current gestures will be deleted, and it will do the same as \(group?.name ?? "").",
                   "המחוות הנוכחיות שלה יימחקו, והיא תפעל בדיוק כמו \(group?.name ?? "")."))
        }
    }

    private func add(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else { return }
        choose(url)
    }

    private func choose(_ url: URL) {
        if let linkTo {
            let id = Bundle(url: url)?.bundleIdentifier ?? ""
            if let own = model.store.app(id), !own.mappings.isEmpty || !own.linked.isEmpty {
                pendingReplace = url   // ask first: its own gestures will be replaced
                return
            }
            if model.store.link(url: url, to: linkTo) { model.refreshEngine(); onAdded(linkTo) }
            dismiss()
        } else if let id = model.store.add(url: url) {
            onAdded(id)
            dismiss()
        }
    }

    private func confirmReplace() {
        guard let url = pendingReplace, let linkTo else { return }
        // Apps that were linked to it stay with the global gestures only
        if model.store.link(url: url, to: linkTo) { model.refreshEngine(); onAdded(linkTo) }
        pendingReplace = nil
        dismiss()
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = L("Add", "הוסף")
        if panel.runModal() == .OK, let url = panel.url { choose(url) }
    }
}
