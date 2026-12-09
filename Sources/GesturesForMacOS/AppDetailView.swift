import SwiftUI

/// The gestures of one app (or of all apps), shown beside the sidebar.
struct AppDetailView: View {
    let model: AppModel
    let bundleID: String
    let removed: () -> Void

    private struct SheetItem: Identifiable {
        let id = UUID()
        let mapping: Mapping?   // nil = new gesture
    }

    @State private var sheet: SheetItem?
    @State private var confirmRemove = false
    @State private var showLinkApp = false

    var body: some View {
        if let app = model.store.app(bundleID) {
            content(app)
        }
    }

    private func subtitle(_ app: AppEntry) -> String {
        if app.bundleID == globalAppID {
            return L("Works in every app, including ones you install later. An app's own gestures take priority.",
                     "פועלות בכל אפליקציה, גם באלה שתתקין בהמשך. מחוות שהוגדרו לאפליקציה מסוימת גוברות עליהן.")
        }
        return L("Gestures for all apps work here too, unless set up differently below.",
                 "המחוות של \"כל האפליקציות\" פועלות כאן גם, אלא אם הוגדרו כאן אחרת.")
    }

    private func content(_ app: AppEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                GroupIconView(app: app, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.displayName).font(.title2.bold())
                    Text(subtitle(app))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button { sheet = SheetItem(mapping: nil) } label: {
                    Label(L("New Gesture", "מחווה חדשה"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if app.bundleID != globalAppID {
                    Menu {
                        Button(L("Add Similar App…", "הוסף אפליקציה שתפעל אותו דבר…"), systemImage: "link") { showLinkApp = true }
                        Divider()
                        Button(L("Remove App", "הסר אפליקציה"), systemImage: "trash", role: .destructive) { confirmRemove = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(L("More", "עוד"))
                }
            }

            if app.bundleID != globalAppID && !app.linked.isEmpty { linkedStrip(app) }

            if app.mappings.isEmpty {
                emptyState(app)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(app.mappings.enumerated()), id: \.element.id) { i, m in
                            if i > 0 { Divider().padding(.leading, 68) }
                            MappingRow(model: model, app: app, mapping: m) { sheet = SheetItem(mapping: m) }
                        }
                    }
                    .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 18)
        .sheet(item: $sheet) { item in
            AddMappingSheet(model: model, app: app, editing: item.mapping)
                .environment(\.layoutDirection, Lang.direction)
        }
        .sheet(isPresented: $showLinkApp) {
            AddAppSheet(model: model, linkTo: app.bundleID) { _ in }
                .environment(\.layoutDirection, Lang.direction)
        }
        .confirmationDialog(L("Remove \(app.name) and all of its gestures?", "להסיר את \(app.name) ואת כל המחוות שלה?"), isPresented: $confirmRemove) {
            Button(L("Remove", "הסר"), role: .destructive) {
                removed()
                model.removeApp(app.bundleID)
            }
        }
    }

    private func emptyState(_ app: AppEntry) -> some View {
        VStack(spacing: 12) {
            Spacer()
            TrackpadGlyph(gesture: Gesture(kind: "swipe", fingers: 2, direction: "left"), width: 64)
            Text(app.bundleID == globalAppID
                 ? L("Add a gesture for all apps, for example a two-finger swipe for Back", "הוסף מחווה לכל האפליקציות, למשל החלקה בשתי אצבעות לחזרה אחורה")
                 : L("Add a gesture and choose what it does in \(app.name)", "הוסף מחווה ובחר מה היא תעשה ב־\(app.name)"))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            Button(L("New Gesture", "מחווה חדשה")) { sheet = SheetItem(mapping: nil) }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    /// The other apps that do exactly the same gestures as this one
    private func linkedStrip(_ app: AppEntry) -> some View {
        HStack(spacing: 8) {
            Text(L("Also works in", "פועל גם ב־"))
                .font(.callout)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(app.linked) { linked in
                        HStack(spacing: 5) {
                            AppIconView(path: linked.path, size: 16)
                            Text(linked.name).font(.callout)
                            Button {
                                model.store.unlink(linked.bundleID, from: app.bundleID)
                                model.refreshEngine()
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.borderless)
                            .help(L("Take \(linked.name) out of the group", "הוצא את \(linked.name) מהקבוצה"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                    }
                    Button { showLinkApp = true } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless)
                        .help(L("Add Similar App", "הוסף אפליקציה שתפעל אותו דבר"))
                }
            }
        }
    }
}

/// One gesture and its action. Click to edit; delete from the hover button or the right-click menu.
private struct MappingRow: View {
    let model: AppModel
    let app: AppEntry
    let mapping: Mapping
    let edit: () -> Void
    @State private var hovering = false

    private var gesture: Gesture? { Gesture(id: mapping.gestureID) }

    private func delete() {
        model.store.removeMapping(app.bundleID, mapping.id)
        model.refreshEngine()
    }

    var body: some View {
        HStack(spacing: 14) {
            TrackpadGlyph(gesture: gesture)
            Text(gesture?.displayTitle ?? mapping.gestureID)
                .lineLimit(2)
            if let warn = gesture.flatMap({ SystemGestures.conflict(for: $0) }) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(L("macOS also uses this gesture: \(warn)", "המחווה הזו משמשת גם את macOS: \(warn)"))
            }
            Spacer(minLength: 8)
            actionChip
            Button(action: delete) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .opacity(hovering ? 1 : 0)
                .help(L("Delete", "מחק"))
                .accessibilityLabel(L("Delete", "מחק"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(hovering ? AnyShapeStyle(.quaternary.opacity(0.4)) : AnyShapeStyle(.clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: edit)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(L("Edit", "ערוך"), systemImage: "pencil", action: edit)
            Button(L("Delete", "מחק"), systemImage: "trash", role: .destructive, action: delete)
        }
        .help(L("Click to edit", "לחץ לעריכה"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: L("Delete", "מחק"), delete)
    }

    private var actionChip: some View {
        HStack(spacing: 5) {
            if mapping.action.kind == .menu {
                Image(systemName: "menubar.rectangle").font(.caption)
                    .help(app.linked.isEmpty
                          ? L("An item from \(app.name)'s menus", "פריט מהתפריטים של \(app.name)")
                          : L("This action comes from \(app.name)'s menus. In the other apps of the group it works only if they have a menu item with the same name.",
                              "הפעולה הזו לקוחה מהתפריטים של \(app.name). באפליקציות האחרות בקבוצה היא תעבוד רק אם יש להן פריט תפריט באותו שם."))
            } else if let key = mapping.action.mediaKey {
                Image(systemName: key.symbol).font(.caption)
            }
            Text(mapping.action.title).lineLimit(1)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.7), in: Capsule())
    }
}
