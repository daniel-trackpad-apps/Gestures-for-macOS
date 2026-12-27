import SwiftUI
import UniformTypeIdentifiers

struct AddAppSheet: View {
    let model: AppModel
    /// When set, the chosen app is linked to this app's group instead of being added on its own
    var linkTo: String? = nil
    /// When true, the chosen app is excluded: the gestures for all apps do not work in it
    var exclude = false
    let onAdded: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    /// An app whose joining affects other apps or its own gestures, waiting for confirmation
    private struct PendingLink {
        let url: URL
        let name: String
        let impact: LinkImpact
    }
    @State private var pendingLink: PendingLink?

    private var group: AppEntry? { linkTo.flatMap { model.store.app($0) } }

    private func isCandidate(_ id: String) -> Bool {
        if exclude { return !model.excluded.contains(id) && !id.isEmpty }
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
            if exclude {
                Text(L("Exclude an App", "החרגת אפליקציה")).font(.title2.bold())
                Text(L("The gestures for all apps won't work in it. Gestures you set up just for it will.",
                       "המחוות של \"כל האפליקציות\" לא יפעלו בה. מחוות שתגדיר לה בנפרד כן יפעלו."))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let group {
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
                                Image(systemName: exclude ? "minus.circle" : "plus.circle").foregroundStyle(.tint)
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
        .background(Theme.current.windowBg)
        .frame(width: 440, height: 480)
        .confirmationDialog(
            L("Add \(pendingLink?.name ?? "") to the group of \(group?.name ?? "")?", "לצרף את \(pendingLink?.name ?? "") לקבוצה של \(group?.name ?? "")?"),
            isPresented: Binding(get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } }),
            presenting: pendingLink
        ) { pending in
            Button(L("Add to Group", "צרף לקבוצה"), role: pending.impact.replacesOwnGestures ? .destructive : nil) { confirmLink() }
            Button(L("Cancel", "ביטול"), role: .cancel) { pendingLink = nil }
        } message: { pending in
            Text(linkMessage(pending))
        }
    }

    /// Says, with names, every app that is affected by joining the group
    private func linkMessage(_ p: PendingLink) -> String {
        let groupName = group?.name ?? ""
        var lines: [String] = []
        if let old = p.impact.leavesGroupOf {
            lines.append(L("It leaves the group of \(old) and stops using the gestures of \(old).",
                           "היא תצא מהקבוצה של \(old) ולא תשתמש יותר במחוות של \(old)."))
        }
        if p.impact.replacesOwnGestures {
            lines.append(L("Its own gestures will be deleted.", "המחוות שלה יימחקו."))
        }
        if !p.impact.movingApps.isEmpty {
            let names = p.impact.movingApps.joined(separator: ", ")
            lines.append(p.impact.movingApps.count == 1
                         ? L("\(names) is linked to it and joins the group too.", "\(names) מקושרת אליה ותצטרף גם היא לקבוצה.")
                         : L("\(names) are linked to it and join the group too.", "\(names) מקושרות אליה ויצטרפו גם הן לקבוצה."))
        }
        lines.append(L("From now on it does the same as \(groupName).", "מעכשיו היא תפעל בדיוק כמו \(groupName)."))
        return lines.joined(separator: "\n")
    }

    private func add(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else { return }
        choose(url)
    }

    private func choose(_ url: URL) {
        if exclude {
            model.exclude(url: url)
            dismiss()
        } else if let linkTo {
            let id = Bundle(url: url)?.bundleIdentifier ?? ""
            let impact = model.store.linkImpact(of: id, to: linkTo)
            if impact.leavesGroupOf != nil || !impact.movingApps.isEmpty || impact.replacesOwnGestures {
                // Ask first: other apps, or its own gestures, are affected
                var name = FileManager.default.displayName(atPath: url.path)
                if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                pendingLink = PendingLink(url: url, name: name, impact: impact)
                return
            }
            if model.store.link(url: url, to: linkTo) { model.refreshEngine(); onAdded(linkTo) }
            dismiss()
        } else if let id = model.store.add(url: url) {
            onAdded(id)
            dismiss()
        }
    }

    private func confirmLink() {
        guard let url = pendingLink?.url, let linkTo else { return }
        // Apps that were linked to it join the group together with it (see AppStore.link)
        if model.store.link(url: url, to: linkTo) { model.refreshEngine(); onAdded(linkTo) }
        pendingLink = nil
        dismiss()
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = exclude ? L("Exclude", "החרג") : L("Add", "הוסף")
        if panel.runModal() == .OK, let url = panel.url { choose(url) }
    }
}
