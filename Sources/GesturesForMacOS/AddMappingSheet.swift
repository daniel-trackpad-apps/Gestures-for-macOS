import SwiftUI

/// Add or edit a gesture, for a specific app or for all apps.
/// A new gesture can be recorded (three repetitions), a known gesture can be detected, or one can be picked from a list.
struct AddMappingSheet: View {
    let model: AppModel
    let app: AppEntry
    let editing: Mapping?
    @Environment(\.dismiss) private var dismiss

    private enum MenuState { case idle, loading, notRunning, empty, loaded }
    private enum RecState { case idle, recording, naming }
    private enum ActionCategory: String, CaseIterable, Identifiable {
        case common, system, shortcuts, appMenu
        var id: String { rawValue }
        var title: String {
            switch self {
            case .common: L("Common", "נפוצות")
            case .system: L("System", "מערכת")
            case .shortcuts: L("Shortcuts", "קיצורים")
            case .appMenu: L("Menu", "תפריט")
            }
        }
        var symbol: String {
            switch self {
            case .common: "sparkles"
            case .system: "slider.horizontal.3"
            case .shortcuts: "command"
            case .appMenu: "list.bullet"
            }
        }
    }
    private struct GesturePickerCategory: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }

    private struct ConflictInfo {
        let system: String?
        let global: GestureAction?
    }

    @State private var gesture: Gesture?
    @State private var capturing = false
    @State private var showGesturePicker = false
    @State private var pulse = false
    @State private var selectedGestureCategory = "swipe"
    @State private var action: GestureAction?

    @State private var rec: RecState = .idle
    @State private var samples: [Stroke] = []
    @State private var recMessage = ""
    @State private var draft: CustomGesture?
    @State private var newName = ""

    @State private var conflict: ConflictInfo?
    @State private var showConflict = false

    @State private var actionCategory: ActionCategory
    @State private var entries: [MenuEntry] = []
    @State private var menuState: MenuState = .idle
    @State private var query = ""

    @State private var recordingKey = false
    @State private var keyMonitor: Any?
    @State private var shortcutName = ""

    private var isGlobal: Bool { app.bundleID == globalAppID }

    init(model: AppModel, app: AppEntry, editing: Mapping? = nil) {
        self.model = model
        self.app = app
        self.editing = editing
        _gesture = State(initialValue: editing.flatMap { Gesture(id: $0.gestureID) })
        _action = State(initialValue: editing?.action)
        _shortcutName = State(initialValue: editing?.action.shortcutName ?? "")
        let oldAction = editing?.action
        if oldAction?.mediaKey != nil {
            _actionCategory = State(initialValue: .system)
        } else if oldAction?.kind == .menu {
            _actionCategory = State(initialValue: .appMenu)
        } else if oldAction?.shortcutName != nil {
            _actionCategory = State(initialValue: .shortcuts)
        } else if let oldAction,
                  BasicActions.all.dropFirst(5).contains(where: { $0.keyCode == oldAction.keyCode && $0.flags == oldAction.flags }) {
            _actionCategory = State(initialValue: .shortcuts)
        } else {
            _actionCategory = State(initialValue: .common)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                GroupIconView(app: app, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(editing == nil ? L("New Gesture", "מחווה חדשה") : L("Edit Gesture", "עריכת מחווה"))
                        .font(.system(size: 22, weight: .bold))
                    Text(isGlobal ? L("For all apps", "לכל האפליקציות") : L("In \(app.name)", "ב־\(app.name)"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.bottom, 4)

            sectionTitle(L("Gesture", "המחווה"))
            gestureSection

            sectionTitle(isGlobal ? L("What it does", "מה היא עושה") : L("What it does in \(app.name)", "מה היא עושה ב־\(app.name)"))
                .padding(.top, 6)
            actionSection

            Rectangle().fill(Theme.current.cardStroke).frame(height: 0.5).padding(.horizontal, -24)
            HStack(spacing: 10) {
                if let action {
                    Text(L("Selected:", "נבחר:")).foregroundStyle(.secondary)
                    ActionTitle(text: action.title)
                }
                Spacer()
                Button(L("Cancel", "ביטול")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("Save", "שמור")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(gesture == nil || action == nil)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .background(Theme.current.windowBg)
        // The sheet stays smaller than the main window frame, even at its minimum size.
        .frame(width: 620, height: 680)
        .onAppear {
            // Menus are read right away, so the search below covers them too
            if !isGlobal { loadMenu() }
            // A new gesture starts by listening: just perform it on the trackpad
            if editing == nil { startCapture() }
        }
        .onChange(of: actionCategory) { _, category in
            if category == .appMenu && !isGlobal && menuState == .idle { loadMenu() }
        }
        .onDisappear {
            model.cancelCapture()
            model.cancelStrokeCapture()
            stopKeyRecord()
        }
        .onChange(of: gesture) { _, new in
            if let g = new { checkConflicts(g) }
        }
        .alert(L("This gesture is already in use", "המחווה הזו כבר בשימוש"), isPresented: $showConflict, presenting: conflict) { c in
            Button(L("Keep It Anyway", "המשך בכל זאת")) { }
            if c.system != nil {
                Button(L("Open System Settings", "פתח הגדרות מערכת")) { openTrackpadSettings() }
            }
            Button(L("Discard Gesture", "בטל את המחווה"), role: .cancel) { gesture = nil }
        } message: { c in
            Text(conflictMessage(c))
        }
    }

    // MARK: Conflicts

    private func checkConflicts(_ g: Gesture) {
        let sys = SystemGestures.conflict(for: g)
        let glob: GestureAction? = isGlobal ? nil : model.store.action(bundleID: globalAppID, gestureID: g.id)
        guard sys != nil || glob != nil else { return }
        conflict = ConflictInfo(system: sys, global: glob)
        showConflict = true
    }

    private func conflictMessage(_ c: ConflictInfo) -> String {
        var parts: [String] = []
        if let s = c.system {
            parts.append(L("macOS already uses this gesture: \(s). If you keep it, both the system and this app will respond, which can be confusing. You can turn off the system gesture in System Settings → Trackpad.", "macOS כבר משתמשת במחווה הזו: \(s). אם תשאיר אותה, גם המערכת וגם האפליקציה יגיבו, והתוצאה עלולה להיות מבלבלת. אפשר לכבות את מחוות המערכת בהגדרות מערכת ← משטח מגע."))
        }
        if let g = c.global {
            parts.append(L("In the global setting (all apps), this gesture is set to \"\(g.title)\". In \(app.name), the action you choose here will run instead of the global one.", "בהגדרה הכללית (כל האפליקציות) המחווה הזו מוגדרת ל־\"\(g.title)\". ב־\(app.name) תתבצע הפעולה שתבחר כאן, במקום הכללית."))
        }
        return parts.joined(separator: "\n\n")
    }

    private func openTrackpadSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Gesture

    /// The action already defined for the selected gesture (excluding the one being edited)
    private var conflictingAction: GestureAction? {
        guard let g = gesture,
              let m = app.mappings.first(where: { $0.gestureID == g.id && $0.id != editing?.id })
        else { return nil }
        return m.action
    }

    private var gestureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let g = gesture {
                selectedGestureView(g)
            } else {
                switch rec {
                case .idle: pickerView
                case .recording: recordingView
                case .naming: namingView
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .formBox()
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 2)
    }

    @ViewBuilder
    private func selectedGestureView(_ g: Gesture) -> some View {
        HStack(spacing: 14) {
            AnimatedTrackpad(gesture: g)
                .frame(width: 66, height: 44)
                .padding(10)
                .background(Theme.current.glyphBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(g.displayTitle).font(.system(size: 15, weight: .semibold))
            Spacer()
            Button(L("Change", "שנה")) { gesture = nil; startCapture() }
                .controlSize(.large)
        }
        if let old = conflictingAction {
            Text(L("This gesture already has the action \"\(old.title)\". Saving will replace it.", "למחווה הזו כבר מוגדרת הפעולה \"\(old.title)\". השמירה תחליף אותה."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.current.accent)
        } else if !isGlobal, let ga = model.store.action(bundleID: globalAppID, gestureID: g.id) {
            Text(L("This gesture also has a global action (\"\(ga.title)\"). The action you choose here will override it in \(app.name).", "למחווה הזו יש גם פעולה כללית (\"\(ga.title)\"). הפעולה שתבחר כאן תגבר עליה ב־\(app.name)."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        if g.kind == "slide" {
            Text(L("Continuous gesture: each step along the edge triggers the action again. To make it work in the opposite direction too, set that direction up separately.", "מחווה רציפה: כל צעד לאורך הקצה מפעיל את הפעולה שוב. כדי שהמחווה תעבוד גם לכיוון ההפוך, הגדר אותו בנפרד."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var pickerView: some View {
        VStack(spacing: 10) {
            Button(action: { if !capturing { startCapture() } }) {
                HStack(spacing: 14) {
                    TrackpadGlyph(gesture: nil, width: 46)
                        .overlay {
                            if capturing {
                                Circle().fill(Color.appTint).frame(width: 9, height: 9)
                                    .opacity(pulse ? 1 : 0.25)
                                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                                    .onAppear { pulse = true }
                                    .onDisappear { pulse = false }
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(capturing ? L("Perform the gesture on the trackpad now", "בצע עכשיו את המחווה על משטח המגע")
                                       : L("Detect a gesture", "זיהוי מחווה"))
                            .fontWeight(.semibold)
                        Text(capturing ? L("Swipe, pinch, tap or rotate. It's recognized automatically.", "החלקה, צביטה, הקשה או סיבוב. היא תזוהה אוטומטית.")
                                       : L("Click, then perform the gesture on the trackpad", "לחץ, ואז בצע את המחווה על משטח המגע"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .softTile(selected: capturing, radius: 12)
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                Button { model.cancelCapture(); capturing = false; showGesturePicker = true } label: {
                    Label(L("Choose from a List", "בחירה מרשימה"), systemImage: "list.bullet")
                }
                Button(action: startNewGesture) {
                    Label(L("Create Custom Gesture", "יצירת מחווה אישית"), systemImage: "scribble")
                }
                Spacer()
            }
            .controlSize(.small)
        }
        .popover(isPresented: $showGesturePicker, arrowEdge: .bottom) {
            gesturePickerPopover
                .frame(width: 440, height: 320)
                .environment(\.layoutDirection, Lang.direction)
        }
    }

    private var gesturePickerCategories: [GesturePickerCategory] {
        var categories = GestureKinds.all.map {
            GesturePickerCategory(id: $0.id, title: $0.title, symbol: gestureCategorySymbol($0.id))
        }
        categories.append(GesturePickerCategory(id: "slide", title: L("Edge Slide", "החלקת קצה"), symbol: "arrow.up.and.down"))
        if !model.customStore.items.isEmpty {
            categories.append(GesturePickerCategory(id: "custom", title: L("Custom", "אישיות"), symbol: "scribble"))
        }
        return categories
    }

    private func gestureCategorySymbol(_ id: String) -> String {
        switch id {
        case "swipe": "hand.draw"
        case "pinch": "arrow.up.left.and.arrow.down.right"
        case "rotate": "arrow.clockwise"
        case "tap": "hand.tap"
        case "hold": "timer"
        case "edge": "arrow.right.to.line"
        case "corner": "rectangle.inset.topright.filled"
        default: "hand.point.up.left"
        }
    }

    private var gesturePickerOptions: [Gesture] {
        switch selectedGestureCategory {
        case "slide": SlideGestures.all
        case "custom": model.customStore.items.map(\.gesture)
        default: GestureKinds.gestures(of: selectedGestureCategory)
        }
    }

    private var gesturePickerPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Choose Gesture", "בחר מחווה"))
                .font(.title3.weight(.semibold))

            LazyVGrid(columns: gestureCategoryColumns, spacing: 7) {
                ForEach(gesturePickerCategories) { category in
                    let selected = selectedGestureCategory == category.id
                    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { selectedGestureCategory = category.id }
                    } label: {
                        Label(category.title, systemImage: category.symbol)
                            .font(.callout.weight(selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .contentShape(shape)
                            .softTile(selected: selected)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView {
                LazyVGrid(columns: tileColumns, spacing: 8) {
                    ForEach(gesturePickerOptions, id: \.id) { option in
                        Button {
                            model.cancelCapture()
                            capturing = false
                            gesture = option
                            showGesturePicker = false
                        } label: {
                            HStack(spacing: 10) {
                                TrackpadGlyph(gesture: option, width: 30)
                                Text(option.displayTitle)
                                    .font(.callout.weight(.medium))
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .softTile(selected: gesture == option)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if selectedGestureCategory == "custom",
                               let custom = model.customStore.items.first(where: { $0.gesture == option }) {
                                Button(L("Delete Custom Gesture", "מחק מחווה אישית"), systemImage: "trash", role: .destructive) {
                                    deleteCustom(custom)
                                }
                            }
                        }
                    }
                }
                .padding(1)
            }
        }
        .padding(18)
    }

    private var recordingView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Perform the gesture on the trackpad three times, in roughly the same way. Any number of fingers works, including drawing a shape.", "בצע את המחווה על משטח המגע, שלוש פעמים, באותה צורה בערך. אפשר עם כל מספר אצבעות, כולל ציור צורה."))
                .font(.callout)
            ProgressView(value: Double(samples.count), total: 3)
            Text(L("Captured \(samples.count) of 3", "נקלטו \(samples.count) מתוך 3")).font(.callout).foregroundStyle(.secondary)
            if !recMessage.isEmpty {
                Text(recMessage).font(.callout).foregroundStyle(.orange)
            }
            Button(L("Cancel", "ביטול")) { cancelRecording() }
        }
    }

    private var namingView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let d = draft {
                Text(draftSummary(d)).font(.callout).foregroundStyle(.secondary)
            }
            TextField(L("Gesture name", "שם למחווה"), text: $newName).textFieldStyle(.roundedBorder)
            HStack {
                Button(L("Try Again", "נסה שוב")) { startNewGesture() }
                Spacer()
                Button(L("Save Gesture", "שמור מחווה")) { saveDraft() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func draftSummary(_ d: CustomGesture) -> String {
        let fingers = d.fingers == 1 ? L("1 finger", "אצבע אחת") : L("\(d.fingers) fingers", "\(d.fingers) אצבעות")
        let place = d.positional ? L("in a fixed spot on the trackpad (edge or corner)", "במקום קבוע על המשטח (קצה או פינה)") : L("anywhere on the trackpad", "בכל מקום על המשטח")
        return L("New gesture captured: \(fingers), \(place).", "נקלטה מחווה חדשה: \(fingers), \(place).")
    }

    private func startCapture() {
        capturing = true
        model.captureNextGesture { g in
            gesture = g
            capturing = false
        }
    }

    // MARK: Creating a new gesture by recording

    private func startNewGesture() {
        model.cancelCapture()
        capturing = false
        samples = []
        recMessage = ""
        draft = nil
        rec = .recording
        model.captureStrokes { s in handleStroke(s) }
    }

    private func handleStroke(_ s: Stroke) {
        if let first = samples.first, first.fingers != s.fingers {
            samples = []
            recMessage = L("The number of fingers differed between repetitions. Starting over.", "מספר האצבעות היה שונה בין החזרות. מתחילים מחדש.")
        } else {
            recMessage = ""
        }
        samples.append(s)
        if samples.count >= 3 { finishRecording() }
    }

    private func finishRecording() {
        model.cancelStrokeCapture()
        switch StrokeMath.train(samples) {
        case .failed(let message):
            recMessage = message
            samples = []
            model.captureStrokes { s in handleStroke(s) }
        case .ok(let g):
            draft = g
            newName = L("Custom Gesture \(model.customStore.items.count + 1)", "מחווה אישית \(model.customStore.items.count + 1)")
            rec = .naming
        }
    }

    private func saveDraft() {
        guard var g = draft else { return }
        let name = newName.trimmingCharacters(in: .whitespaces)
        let base = name.isEmpty ? L("Custom Gesture", "מחווה אישית") : name
        var candidate = base
        var suffix = 2
        while model.customStore.items.contains(where: { $0.name.localizedCaseInsensitiveCompare(candidate) == .orderedSame }) {
            candidate = "\(base) \(suffix)"
            suffix += 1
        }
        g.name = candidate
        model.customStore.add(g)
        model.refreshEngine()
        draft = nil
        rec = .idle
        gesture = g.gesture
    }

    private func cancelRecording() {
        model.cancelStrokeCapture()
        samples = []
        recMessage = ""
        draft = nil
        rec = .idle
    }

    private func deleteCustom(_ c: CustomGesture) {
        model.customStore.remove(c.id)
        model.store.removeMappings(gestureID: c.gesture.id)
        model.refreshEngine()
        if gesture == c.gesture { gesture = nil }
    }

    // MARK: Action

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(isGlobal ? L("Search actions", "חיפוש פעולה")
                                   : L("Search actions, including \(app.name)'s menus", "חיפוש פעולה, כולל התפריטים של \(app.name)"),
                          text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .formBox(radius: 10)

            if query.isEmpty {
                HStack(spacing: 6) {
                    ForEach(ActionCategory.allCases.filter { $0 != .appMenu || !isGlobal }) { category in
                        categoryChip(category)
                    }
                    Spacer()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if action?.shortcutName != nil { shortcutNamingField }
                    if !query.isEmpty {
                        searchResults
                    } else {
                        switch actionCategory {
                        case .common:
                            basicList(Array(BasicActions.all.prefix(5)), title: nil)
                        case .system:
                            systemList
                        case .shortcuts:
                            basicList(Array(BasicActions.all.dropFirst(5)), title: L("Keyboard shortcuts", "קיצורי מקלדת"))
                            suggestionList
                            Button {
                                recordingKey ? stopKeyRecord() : startKeyRecord()
                            } label: {
                                Label(recordingKey ? L("Press the shortcut… (Esc to cancel)", "הקש את הקיצור… (Esc לביטול)") : L("Record Your Own Shortcut", "הקלטת קיצור משלך"),
                                      systemImage: "keyboard")
                            }
                            .controlSize(.large)
                        case .appMenu:
                            moreSection
                        }
                    }
                    if isGlobal && actionCategory != .system {
                        Text(L("The action runs in the active app if it supports the shortcut.", "הפעולה תתבצע באפליקציה הפעילה אם היא תומכת בקיצור."))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func categoryChip(_ category: ActionCategory) -> some View {
        let selected = actionCategory == category
        let t = Theme.current
        return Button { actionCategory = category } label: {
            Text(category.title)
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : t.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(selected ? t.accent : t.cardBg, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? .clear : t.cardStroke, lineWidth: 0.75))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// One action in a list: icon, name, an optional line of detail, its keys, and a check when chosen
    private func actionRow(symbol: String, title: String, detail: String = "", keys: String = "",
                           selected: Bool, pick: @escaping () -> Void) -> some View {
        let t = Theme.current
        return Button(action: pick) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? t.accent : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: selected ? .semibold : .regular))
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if !keys.isEmpty { ActionTitle(text: keys) }
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(t.accent)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 14)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, detail.isEmpty ? 10 : 8)
            .background(selected ? t.accent.opacity(0.09) : .clear)
            .overlay(alignment: .bottom) { Rectangle().fill(t.cardStroke.opacity(0.6)).frame(height: 0.5).padding(.leading, 48) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A white group holding a list of rows, like in System Settings
    private func rowGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVStack(spacing: 0) { content() }
            .formBox(radius: 12)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var shortcutNamingField: some View {
        HStack(spacing: 8) {
            Text(L("Shortcut name", "שם הקיצור"))
                .foregroundStyle(.secondary)
            TextField(L("For example: Save the document", "למשל: שמירת המסמך"), text: $shortcutName)
                .textFieldStyle(.roundedBorder)
                .onChange(of: shortcutName) { _, value in
                    guard var current = action, current.shortcutName != nil else { return }
                    current.shortcutName = value
                    current.title = value.isEmpty ? L("Custom keyboard shortcut", "קיצור מקלדת מותאם") : value
                    action = current
                }
        }
    }

    private let gestureCategoryColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    private let tileColumns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 2)
    }

    private func basicList(_ actions: [BasicAction], title: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { sectionHeader(title) }
            rowGroup {
                ForEach(actions) { b in
                    actionRow(symbol: b.symbol, title: b.title, keys: b.keyLabel,
                              selected: action?.kind == .shortcut && action?.shortcutName == nil && action?.keyCode == b.keyCode && action?.flags == b.flags) {
                        action = b.action
                    }
                }
            }
        }
    }

    private var systemList: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L("Volume, brightness and playback", "עוצמת קול, בהירות וניגון"))
            rowGroup {
                ForEach(MediaKey.allCases, id: \.rawValue) { k in
                    actionRow(symbol: k.symbol, title: k.title, selected: action?.mediaKey == k) { action = k.action }
                }
            }
        }
    }

    private var suggestionList: some View {
        let suggestions = ShortcutSuggestions.common + ShortcutSuggestions.appSpecific(bundleID: app.bundleID)
        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader(isGlobal ? L("Useful shortcuts", "קיצורים שימושיים") : L("Suggested for \(app.name)", "מומלצים ל־\(app.name)"))
            rowGroup {
                ForEach(suggestions) { item in
                    actionRow(symbol: "command", title: item.name, detail: item.detail, keys: item.keyLabel,
                              selected: action?.shortcutName == item.name) {
                        action = item.action; shortcutName = item.name
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isGlobal {
                sectionHeader(L("Everything in \(app.name)'s menus", "כל מה שיש בתפריטים של \(app.name)"))
                menuContent
            }
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        switch menuState {
        case .idle, .loading:
            HStack { ProgressView().controlSize(.small); Text(L("Reading the app's menus…", "קורא את התפריטים של האפליקציה…")) }
        case .notRunning:
            VStack(alignment: .leading, spacing: 8) {
                Text(L("The app isn't running right now. Launch it to read its actions.", "האפליקציה לא פתוחה כרגע. כדי לקרוא את הפעולות שלה צריך להפעיל אותה."))
                    .foregroundStyle(.secondary)
                Button(L("Launch and Read Actions", "הפעל וקרא את הפעולות")) { launchAndLoad() }
            }
        case .empty:
            VStack(alignment: .leading, spacing: 8) {
                Text(L("No actions found. Make sure Accessibility permission is granted and the app is open.", "לא נמצאו פעולות. ודא שאישור הנגישות ניתן, ושהאפליקציה פתוחה."))
                    .foregroundStyle(.secondary)
                Button(L("Try Again", "נסה שוב")) { loadMenu() }
            }
        case .loaded:
            rowGroup {
                ForEach(entries.prefix(300)) { e in
                    actionRow(symbol: "filemenu.and.selection", title: e.title, detail: e.section, keys: e.shortcut,
                              selected: action?.kind == .menu && action?.menuPath == e.path) { pickMenu(e) }
                }
            }
        }
    }

    private func pickMenu(_ e: MenuEntry) {
        let tail = e.path.suffix(2).joined(separator: " › ")
        action = GestureAction(kind: .menu, title: tail, menuPath: e.path)
    }

    // MARK: One search across every kind of action

    private struct Hit: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let detail: String
        let label: String
        let selected: Bool
        let pick: () -> Void
    }

    private var searchHits: [Hit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        func match(_ parts: String...) -> Bool { parts.contains { $0.localizedCaseInsensitiveContains(q) } }
        var hits: [Hit] = []
        for b in BasicActions.all where match(b.title, b.keyLabel) {
            hits.append(Hit(id: "b" + b.title, symbol: b.symbol, title: b.title, detail: "", label: b.keyLabel,
                            selected: action?.kind == .shortcut && action?.shortcutName == nil && action?.keyCode == b.keyCode && action?.flags == b.flags,
                            pick: { action = b.action }))
        }
        for k in MediaKey.allCases where match(k.title) {
            hits.append(Hit(id: "m" + k.rawValue, symbol: k.symbol, title: k.title, detail: L("System", "מערכת"), label: "",
                            selected: action?.mediaKey == k, pick: { action = k.action }))
        }
        let suggestions = ShortcutSuggestions.common + ShortcutSuggestions.appSpecific(bundleID: app.bundleID)
        for item in suggestions where match(item.name, item.detail, item.keyLabel) {
            hits.append(Hit(id: "s" + item.name, symbol: "command", title: item.name, detail: item.detail, label: item.keyLabel,
                            selected: action?.shortcutName == item.name,
                            pick: { action = item.action; shortcutName = item.name }))
        }
        if !isGlobal {
            for e in entries where match(e.id, e.shortcut) {
                hits.append(Hit(id: "e" + e.id, symbol: "filemenu.and.selection", title: e.title, detail: e.section, label: e.shortcut,
                                selected: action?.kind == .menu && action?.menuPath == e.path,
                                pick: { pickMenu(e) }))
                if hits.count > 200 { break }
            }
        }
        return hits
    }

    @ViewBuilder
    private var searchResults: some View {
        let hits = searchHits
        if hits.isEmpty {
            Text(L("No actions match \"\(query)\"", "לא נמצאה פעולה שמתאימה ל־\"\(query)\""))
                .foregroundStyle(.secondary)
            if !isGlobal && menuState == .notRunning {
                Button(L("Launch \(app.name) to Search Its Menus", "הפעל את \(app.name) כדי לחפש בתפריטים שלה")) { launchAndLoad() }
            }
        } else {
            rowGroup {
                ForEach(hits) { h in
                    actionRow(symbol: h.symbol, title: h.title, detail: h.detail, keys: h.label, selected: h.selected, pick: h.pick)
                }
            }
        }
    }

    private func loadMenu() {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first else {
            menuState = .notRunning
            return
        }
        menuState = .loading
        let pid = running.processIdentifier
        Task { @MainActor in
            let list = await Task.detached(priority: .userInitiated) { MenuReader.read(pid: pid) }.value
            entries = list
            menuState = list.isEmpty ? .empty : .loaded
        }
    }

    private func launchAndLoad() {
        menuState = .loading
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path),
                                           configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            loadMenu()
        }
    }

    // MARK: Manual keyboard shortcut

    private func startKeyRecord() {
        stopKeyRecord()
        recordingKey = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {   // Esc
                stopKeyRecord()
                return nil
            }
            let m = event.modifierFlags
            var flags: UInt64 = 0
            if m.contains(.command) { flags |= CGEventFlags.maskCommand.rawValue }
            if m.contains(.shift) { flags |= CGEventFlags.maskShift.rawValue }
            if m.contains(.option) { flags |= CGEventFlags.maskAlternate.rawValue }
            if m.contains(.control) { flags |= CGEventFlags.maskControl.rawValue }
            shortcutName = action?.shortcutName ?? ""
            action = GestureAction(kind: .shortcut, title: L("Custom keyboard shortcut", "קיצור מקלדת מותאם"), shortcutName: shortcutName, keyCode: event.keyCode, flags: flags)
            shortcutName = ""
            stopKeyRecord()
            return nil
        }
    }

    private func stopKeyRecord() {
        if let monitor = keyMonitor { NSEvent.removeMonitor(monitor) }
        keyMonitor = nil
        recordingKey = false
    }

    // MARK: Saving

    private func save() {
        guard let g = gesture, let a = action else { return }
        if a.shortcutName != nil {
            var named = a
            let clean = (a.shortcutName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            named.shortcutName = clean.isEmpty ? L("Shortcut · \(ShortcutFormat.symbols(flags: a.flags))\(keyName(a.keyCode))", "קיצור · \(ShortcutFormat.symbols(flags: a.flags))\(keyName(a.keyCode))") : clean
            named.title = named.shortcutName!
            persist(g, named)
            return
        }
        persist(g, a)
    }

    private func keyName(_ code: UInt16) -> String {
        // Create a display fallback for a recorded shortcut without relying on keyboard layout state.
        let names: [UInt16: String] = [36:"↩",48:"⇥",49:L("Space", "רווח"),51:"⌫",53:"⎋",123:"←",124:"→",125:"↓",126:"↑"]
        if let name = names[code] { return name }
        let chars: [UInt16: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",31:"O",32:"U",34:"I",35:"P",37:"L",38:"J",40:"K",45:"N",46:"M"]
        return chars[code] ?? L("Key \(code)", "מקש \(code)")
    }

    private func persist(_ g: Gesture, _ a: GestureAction) {
        if let editing {
            model.store.updateMapping(app.bundleID, id: editing.id, gestureID: g.id, action: a)
        } else {
            model.store.setMapping(app.bundleID, gestureID: g.id, action: a)
        }
        model.refreshEngine()
        dismiss()
    }
}
