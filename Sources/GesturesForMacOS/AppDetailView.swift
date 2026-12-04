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
        .confirmationDialog(L("Remove \(app.name) and all of its gestures?", "להסיר את \(app.name) ואת כל המחוות שלה?"), isPresented: $confirmRemove) {
            Button(L("Remove", "הסר"), role: .destructive) {
                model.removeApp(app.bundleID)
                back()
            }
        }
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
