import SwiftUI

struct AppDetailView: View {
    let model: AppModel
    let bundleID: String
    let back: () -> Void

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
        if app.bundleID == globalAppID {
            return n == 0 ? L("No global gestures yet", "עדיין אין מחוות כלליות") : L("Gestures for all apps, including new ones: \(n)", "\(n) מחוות שפועלות בכל האפליקציות, גם בחדשות")
        }
        return n == 0 ? L("No gestures yet", "עדיין אין מחוות") : L("Gestures: \(n)", "\(n) מחוות מוגדרות")
    }

    private func content(_ app: AppEntry) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: back) {
                Label(L("Apps", "אפליקציות"), systemImage: "chevron.backward")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)

            HStack(spacing: 14) {
                AppIconView(path: app.path, size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.displayName).font(.largeTitle.bold())
                    Text(subtitle(app)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { sheet = SheetItem(mapping: nil) } label: { Label(L("Add Gesture", "הוסף מחווה"), systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }

            if app.bundleID != globalAppID { linkedStrip(app) }

            if app.mappings.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "hand.draw")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(app.bundleID == globalAppID
                         ? L("Add a global gesture, for example a two-finger swipe for Back, and it will work in every app that supports it, including apps you install later", "הוסף מחווה כללית, למשל החלקה בשתי אצבעות לחזרה אחורה, והיא תפעל בכל אפליקציה שתומכת בזה, כולל אפליקציות שתתקין בהמשך")
                         : L("Add a gesture and choose what it does in this app", "הוסף מחווה ובחר מה היא תעשה באפליקציה הזו"))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(app.mappings) { m in mappingRow(m, app) }
                    }
                    .padding(.vertical, 4)
                }
            }

            if app.bundleID != globalAppID {
                HStack {
                    Spacer()
                    Button(L("Remove App", "הסר אפליקציה"), role: .destructive) { confirmRemove = true }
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
                model.removeApp(app.bundleID)
                back()
            }
        }
    }

    /// The other apps that do exactly the same gestures as this one
    private func linkedStrip(_ app: AppEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "link").foregroundStyle(.secondary)
            Text(app.linked.isEmpty ? L("Only in \(app.name)", "רק ב־\(app.name)") : L("Works the same in:", "פועל אותו דבר גם ב:"))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(app.linked) { linked in
                        HStack(spacing: 6) {
                            AppIconView(path: linked.path, size: 20)
                            Text(linked.name).font(.callout)
                            Button {
                                model.store.unlink(linked.bundleID, from: app.bundleID)
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help(L("Take \(linked.name) out of the group", "הוצא את \(linked.name) מהקבוצה"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.10), in: Capsule())
                    }
                }
            }
            Button { showLinkApp = true } label: {
                Label(L("Add an App That Works the Same", "הוסף אפליקציה שתפעל אותו דבר"), systemImage: "plus.circle")
            }
            .help(L("Similar apps, like browsers, can share the same gestures. Changes apply to all of them.",
                    "אפליקציות דומות, כמו דפדפנים, יכולות לחלוק את אותן מחוות. כל שינוי יחול על כולן."))
        }
        .padding(10)
        .glassCard(radius: 12)
    }

    private func mappingRow(_ m: Mapping, _ app: AppEntry) -> some View {
        let gesture = Gesture(id: m.gestureID)
        return HStack(spacing: 12) {
            Image(systemName: gesture?.displaySymbol ?? "hand.point.up.left")
                .font(.title3)
                .frame(width: 30)
                .foregroundStyle(.tint)
            Text(gesture?.displayTitle ?? m.gestureID).font(.headline)
            Image(systemName: "arrow.forward").foregroundStyle(.tertiary)
            Chip(text: m.action.title)
            if m.action.kind == .menu && !app.linked.isEmpty {
                Image(systemName: "menubar.rectangle")
                    .foregroundStyle(.secondary)
                    .help(L("This action comes from \(app.name)'s menus. In the other apps of the group it works only if they have a menu item with the same name.",
                            "הפעולה הזו לקוחה מהתפריטים של \(app.name). באפליקציות האחרות בקבוצה היא תעבוד רק אם יש להן פריט תפריט באותו שם."))
            }
            if let warn = gesture.flatMap({ SystemGestures.conflict(for: $0) }) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(L("macOS also uses this gesture: \(warn)", "המחווה הזו משמשת גם את macOS: \(warn)"))
            }
            Spacer()
            Image(systemName: "pencil").foregroundStyle(.tertiary)
            Button {
                model.store.removeMapping(app.bundleID, m.id)
                model.refreshEngine()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L("Delete", "מחק"))
        }
        .padding(12)
        .contentShape(Rectangle())
        .onTapGesture { sheet = SheetItem(mapping: m) }
        .glassCard()
        .help(L("Click to edit", "לחץ לעריכה"))
    }
}
