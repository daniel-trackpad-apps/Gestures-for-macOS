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
        let n = app.mappings.count
        let count = n == 0 ? L("No gestures yet", "עדיין אין מחוות") : (n == 1 ? L("1 gesture", "מחווה אחת") : L("\(n) gestures", "\(n) מחוות"))
        if app.bundleID == globalAppID {
            return count + L(" · in every app", " · בכל האפליקציות")
        }
        return count + L(" · plus the gestures for all apps", " · ועוד המחוות של כל האפליקציות")
    }

    private func content(_ app: AppEntry) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 14) {
                GroupIconView(app: app, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.displayName).font(.system(size: 26, weight: .bold))
                    Text(subtitle(app))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .help(app.bundleID == globalAppID
                              ? L("These work in every app, including ones you install later. An app's own gestures take priority.",
                                  "פועלות בכל אפליקציה, גם באלה שתתקין בהמשך. מחוות שהוגדרו לאפליקציה מסוימת גוברות עליהן.")
                              : L("Gestures for all apps work here too, unless set up differently here.",
                                  "המחוות של \"כל האפליקציות\" פועלות כאן גם, אלא אם הוגדרו כאן אחרת."))
                }
                Spacer(minLength: 8)
                Button { sheet = SheetItem(mapping: nil) } label: {
                    Label(L("New Gesture", "מחווה חדשה"), systemImage: "plus")
                }
                .buttonStyle(.warmProminent)
                .controlSize(.large)
                if app.bundleID != globalAppID {
                    Menu {
                        Button(L("Add Similar App…", "הוסף אפליקציה שתפעל אותו דבר…"), systemImage: "link") { showLinkApp = true }
                        Divider()
                        Button(L("Remove App", "הסר אפליקציה"), systemImage: "trash", role: .destructive) { confirmRemove = true }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.current.text)
                            .frame(width: 34, height: 32)
                            .card(radius: 9)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(L("More", "עוד"))
                    .accessibilityLabel(L("More", "עוד"))
                }
            }

            if app.bundleID != globalAppID && !app.linked.isEmpty { linkedStrip(app) }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 16) {
                    ForEach(app.mappings) { m in
                        let g = Gesture(id: m.gestureID)
                        GestureCard(
                            gesture: g,
                            gestureTitle: g?.displayTitle ?? m.gestureID,
                            action: m.action,
                            warning: g.flatMap { SystemGestures.conflict(for: $0) },
                            menuHint: app.linked.isEmpty
                                ? L("An item from \(app.name)'s menus", "פריט מהתפריטים של \(app.name)")
                                : L("This action comes from \(app.name)'s menus. In the other apps of the group it works only if they have a menu item with the same name.",
                                    "הפעולה הזו לקוחה מהתפריטים של \(app.name). באפליקציות האחרות בקבוצה היא תעבוד רק אם יש להן פריט תפריט באותו שם."),
                            edit: { sheet = SheetItem(mapping: m) },
                            delete: {
                                model.store.removeMapping(app.bundleID, m.id)
                                model.refreshEngine()
                            })
                    }
                    AddGestureCard { sheet = SheetItem(mapping: nil) }
                }
                .padding(12)   // room for the shadows and the lean of the cards

                if app.mappings.isEmpty {
                    Text(app.bundleID == globalAppID
                         ? L("Add a gesture for all apps, for example a two-finger swipe for Back", "הוסף מחווה לכל האפליקציות, למשל החלקה בשתי אצבעות לחזרה אחורה")
                         : L("Add a gesture and choose what it does in \(app.name)", "הוסף מחווה ובחר מה היא תעשה ב־\(app.name)"))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.horizontal, -12)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .sheet(item: $sheet) { item in
            AddMappingSheet(model: model, app: app, editing: item.mapping)
                .environment(\.layoutDirection, Lang.direction)
                .themed()
        }
        .sheet(isPresented: $showLinkApp) {
            AddAppSheet(model: model, linkTo: app.bundleID) { _ in }
                .environment(\.layoutDirection, Lang.direction)
                .themed()
        }
        .confirmationDialog(L("Remove \(app.name) and all of its gestures?", "להסיר את \(app.name) ואת כל המחוות שלה?"), isPresented: $confirmRemove) {
            Button(L("Remove", "הסר"), role: .destructive) {
                removed()
                model.removeApp(app.bundleID)
            }
        }
    }

    /// The other apps that do exactly the same gestures as this one
    private func linkedStrip(_ app: AppEntry) -> some View {
        HStack(spacing: 8) {
            Text(L("Also works in", "פועל גם ב־"))
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                    ForEach(app.linked) { linked in
                        HStack(spacing: 5) {
                            AppIconView(path: linked.path, size: 16)
                            Text(linked.name).font(.callout)
                            Button {
                                model.store.unlink(linked.bundleID, from: app.bundleID)
                                model.refreshEngine()
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help(L("Take \(linked.name) out of the group", "הוצא את \(linked.name) מהקבוצה"))
                            .accessibilityLabel(L("Take \(linked.name) out of the group", "הוצא את \(linked.name) מהקבוצה"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.current.cardBg, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.current.cardStroke, lineWidth: 0.75))
                    }
                    Button { showLinkApp = true } label: {
                        Label(L("Add", "הוסף"), systemImage: "plus").font(.callout)
                    }
                    .buttonStyle(.borderless)
                    .help(L("Add Similar App", "הוסף אפליקציה שתפעל אותו דבר"))
            }
            Spacer(minLength: 0)
        }
    }
}

