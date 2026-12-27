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
    @State private var showMore = false
    @State private var showExclude = false

    var body: some View {
        if let app = model.store.app(bundleID) {
            content(app)
        }
    }

    private func subtitle(_ app: AppEntry) -> String {
        let n = app.mappings.count
        let count = n == 0 ? L("No gestures yet", "עדיין אין מחוות") : (n == 1 ? L("1 gesture", "מחווה אחת") : L("\(n) gestures", "\(n) מחוות"))
        if app.bundleID == globalAppID {
            if !model.excluded.items.isEmpty { return count }   // the strip below says where they work
            return count + L(" · in every app", " · בכל האפליקציות")
        }
        if model.excluded.contains(app.bundleID) {
            return count + L(" · without the gestures for all apps", " · בלי המחוות של כל האפליקציות")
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
                              : model.excluded.contains(app.bundleID)
                              ? L("This app is excluded: only its own gestures work here.", "האפליקציה מוחרגת: רק המחוות שלה פועלות כאן.")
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
                    // Our own small menu, so it opens inside the window and in the app's look
                    Button { showMore.toggle() } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.current.text)
                            .frame(width: 34, height: 32)
                            .card(selected: showMore, radius: 9)
                    }
                    .buttonStyle(.plain)
                    .help(L("More", "עוד"))
                    .accessibilityLabel(L("More", "עוד"))
                }
            }

            if app.bundleID == globalAppID {
                ExcludedAppsStrip(model: model) { showExclude = true }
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
                    // The example is a gesture macOS never uses (a three-finger pinch), so it works as described
                    Text(app.bundleID == globalAppID
                         ? L("Add a gesture for all apps, for example a three-finger pinch to close a window", "הוסף מחווה לכל האפליקציות, למשל צביטה בשלוש אצבעות לסגירת חלון")
                         : L("Add a gesture and choose what it does in \(app.name)", "הוסף מחווה ובחר מה היא תעשה ב־\(app.name)"))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                    if app.bundleID == globalAppID {
                        let list = starters
                        if !list.isEmpty {
                            starterCards(list)
                                .padding(.horizontal, 12)
                                .padding(.top, 6)
                        }
                    }
                }
            }
            .padding(.horizontal, -12)
        }
        .overlay(alignment: .topTrailing) {
            if showMore {
                ZStack(alignment: .topTrailing) {
                    Color.white.opacity(0.001)
                        .onTapGesture { showMore = false }
                    PanelMenu(items: [
                        .init(title: L("Add Similar App…", "הוסף אפליקציה שתפעל אותו דבר…"), symbol: "link") { showLinkApp = true },
                        model.excluded.contains(app.bundleID)
                            ? .init(title: L("Include in All Apps", "בטל החרגה מ\"כל האפליקציות\""), symbol: "checkmark.circle") { model.setExcluded(app.bundleID, false) }
                            : .init(title: L("Exclude from All Apps", "החרג מ\"כל האפליקציות\""), symbol: "nosign") { model.setExcluded(app.bundleID, true) },
                        .init(title: L("Remove App", "הסר אפליקציה"), symbol: "trash", destructive: true) { confirmRemove = true },
                    ], close: { showMore = false })
                    .padding(.top, 40)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: showMore)
        .onExitCommand { showMore = false }
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .frame(maxWidth: 860)              // on a wide window the content stays together in the middle
        .frame(maxWidth: .infinity)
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
        .sheet(isPresented: $showExclude) {
            AddAppSheet(model: model, exclude: true) { _ in }
                .environment(\.layoutDirection, Lang.direction)
                .themed()
        }
        .confirmationDialog(RemoveAppText.title(app.name, linked: model.store.linkedAppNames(of: app.bundleID)),
                            isPresented: $confirmRemove) {
            Button(L("Remove", "הסר"), role: .destructive) {
                removed()
                model.removeApp(app.bundleID)
            }
        } message: {
            if let text = RemoveAppText.message(linked: model.store.linkedAppNames(of: app.bundleID)) {
                Text(text)
            }
        }
    }

    // MARK: First gestures, one click each

    private struct Starter: Identifiable {
        let gesture: Gesture
        let action: GestureAction
        var id: String { gesture.id }
    }

    /// Ready-made gestures for an empty "All Apps", only ones that macOS itself does not use on this Mac
    /// (checked now, by the user's trackpad settings) and that do not repeat an action.
    private var starters: [Starter] {
        let cmd = CGEventFlags.maskCommand.rawValue
        let closeWindow = BasicActions.all.first { $0.keyCode == 13 && $0.flags == cmd }?.action
        let newTab = BasicActions.all.first { $0.keyCode == 17 && $0.flags == cmd }?.action
        let reload = BasicActions.all.first { $0.keyCode == 15 && $0.flags == cmd }?.action
        let minimize = ShortcutSuggestions.common.first { $0.keyCode == 46 && $0.flags == cmd }?.action
        let mute = MediaKey.mute.action
        let candidates: [(Gesture, GestureAction?)] = [
            (Gesture(kind: "tap", fingers: 3, direction: ""), closeWindow),
            (Gesture(kind: "swipe", fingers: 4, direction: "down"), minimize),
            (Gesture(kind: "pinch", fingers: 4, direction: "in"), mute),
            (Gesture(kind: "pinch", fingers: 3, direction: "in"), closeWindow),
            (Gesture(kind: "pinch", fingers: 3, direction: "out"), newTab),
            (Gesture(kind: "rotate", fingers: 3, direction: "cw"), reload),
            (Gesture(kind: "pinch", fingers: 3, direction: "out"), mute),
        ]
        var result: [Starter] = []
        for (g, a) in candidates {
            guard let a, SystemGestures.conflict(for: g) == nil,
                  !result.contains(where: { $0.gesture == g || $0.action == a }) else { continue }
            result.append(Starter(gesture: g, action: a))
            if result.count == 3 { break }
        }
        return result
    }

    private func starterCards(_ list: [Starter]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Or add one with a click:", "או הוסף אחת בלחיצה:"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(list) { s in
                    Button { addStarter(s) } label: {
                        HStack(spacing: 10) {
                            AnimatedTrackpad(gesture: s.gesture, animate: false)
                                .frame(width: 36, height: 24)
                                .padding(5)
                                .background(Theme.current.glyphBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.gesture.displayTitle)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text(s.action.title)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.current.accent)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(radius: 12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Add \(s.gesture.displayTitle): \(s.action.title)", "הוסף \(s.gesture.displayTitle): \(s.action.title)"))
                }
            }
        }
    }

    private func addStarter(_ s: Starter) {
        model.store.setMapping(globalAppID, gestureID: s.gesture.id, action: s.action)
        model.refreshEngine()
        model.showNotice(L("Added. To try it, switch to another app – gestures don't run while this window is in front.",
                           "נוסף. כדי לנסות, עבור לאפליקציה אחרת – מחוות לא פועלות כשהחלון הזה בחזית."))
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


/// A small menu drawn inside the window, in the app's own look (a system menu may open outside the window)
struct PanelMenu: View {
    struct Item: Identifiable {
        let id = UUID()
        let title: String
        let symbol: String
        var destructive = false
        let action: () -> Void
    }
    let items: [Item]
    let close: () -> Void
    @State private var hovered: UUID?
    private let theme = Theme.current

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items) { item in
                Button {
                    close()
                    item.action()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 12.5, weight: .medium))
                            .frame(width: 18)
                        Text(item.title).font(.system(size: 13.5)).lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(item.destructive ? Color(red: 0.70, green: 0.20, blue: 0.15) : theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(hovered == item.id ? theme.glyphBg : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? item.id : (hovered == item.id ? nil : hovered) }
            }
        }
        .padding(5)
        .frame(minWidth: 220)
        .fixedSize()
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(theme.cardBg)
                .shadow(color: theme.ink.opacity(0.18), radius: 14, y: 6)
        }
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.cardStroke, lineWidth: 0.75))
    }
}
