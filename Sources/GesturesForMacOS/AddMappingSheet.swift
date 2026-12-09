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


    @State private var gesture: Gesture?
    @State private var capturing = false
    @State private var showGesturePicker = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var customToDelete: CustomGesture?
    @State private var pulse = false
    @State private var selectedGestureCategory = "swipe"
    @State private var action: GestureAction?

    @State private var rec: RecState = .idle
    @State private var samples: [Stroke] = []
    @State private var recMessage = ""
    @State private var draft: CustomGesture?
    @State private var newName = ""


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
                GroupIconView(app: app, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(editing == nil ? L("New Gesture", "מחווה חדשה") : L("Edit Gesture", "עריכת מחווה"))
                        .font(.system(size: 19, weight: .bold))
                    Text(isGlobal ? L("For all apps", "לכל האפליקציות") : L("In \(app.name)", "ב־\(app.name)"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.bottom, 0)

            if showGesturePicker || (gesture == nil && rec == .idle) {
                gesturePickerPage
            } else {
            // One scroll for the whole window; the tabs and search stay on top while scrolling
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10, pinnedViews: [.sectionHeaders]) {
                    sectionTitle(L("Gesture", "המחווה"))
                    gestureSection
                    Section {
                        actionContent
                    } header: {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionTitle(isGlobal ? L("What it does", "מה היא עושה") : L("What it does in \(app.name)", "מה היא עושה ב־\(app.name)"))
                            actionTabsRow
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.current.windowBg)
                    }
                }
                .padding(4)
            }
            .padding(-4)
            .frame(maxHeight: .infinity)
            }

            Rectangle().fill(Theme.current.cardStroke).frame(height: 0.5).padding(.horizontal, -24)
            HStack(spacing: 10) {
                if let action {
                    Text(L("Selected:", "נבחר:")).font(.system(size: 12)).foregroundStyle(.secondary)
                    if let keys = ActionTitle.keys(in: action.title) {
                        KeyCaps(keys, size: 10.5)
                    } else {
                        Text(action.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    }
                } else if gesture != nil {
                    Text(L("Choose what the gesture does", "בחר מה המחווה תעשה")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Cancel", "ביטול")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.warm)
                Button(L("Save", "שמור")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.warmProminent)
                    .disabled(gesture == nil || action == nil)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .background(Theme.current.windowBg)
        // The sheet stays smaller than the main window frame, even at its minimum size.
        .frame(width: 600, height: 580)
        .onAppear {
            // Menus are read right away, so the search below covers them too
            if !isGlobal { loadMenu() }
            // A new gesture starts by listening: just perform it on the trackpad
        }
        .onChange(of: query) { _, _ in stopKeyRecord(); stopListening() }
        .onChange(of: action) { _, _ in stopListening() }
        .onChange(of: actionCategory) { _, category in
            stopKeyRecord()
            stopListening()
            if category == .appMenu && !isGlobal && menuState == .idle { loadMenu() }
        }
        .onDisappear {
            model.cancelCapture()
            model.cancelStrokeCapture()
            stopKeyRecord()
        }
    }

    // MARK: Conflicts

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
                case .idle: EmptyView()
                case .recording: recordingView
                case .naming: namingView
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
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
                .frame(width: 54, height: 36)
                .padding(7)
                .background(Theme.current.glyphBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(g.displayTitle).font(.system(size: 15, weight: .semibold))
            Spacer()
            Button(L("Change", "שנה")) { showGesturePicker = true }
                .buttonStyle(.warm)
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
        if let sys = SystemGestures.conflict(for: g) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.current.accent)
                Text(L("macOS also uses this gesture (\(sys)), so both will respond. You can turn it off in System Settings.",
                       "גם macOS משתמשת במחווה הזו (\(sys)), ולכן שתיהן יגיבו. אפשר לכבות אותה בהגדרות המערכת."))
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(L("Open Settings", "פתח הגדרות")) { openTrackpadSettings() }
                    .buttonStyle(.warm)
                    .controlSize(.small)
            }
        }
        if g.kind == "slide" {
            Text(L("Continuous gesture: each step along the edge triggers the action again. To make it work in the opposite direction too, set that direction up separately.", "מחווה רציפה: כל צעד לאורך הקצה מפעיל את הפעולה שוב. כדי שהמחווה תעבוד גם לכיוון ההפוך, הגדר אותו בנפרד."))
                .font(.caption)
                .foregroundStyle(.secondary)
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

    /// Shown after "Detect on Trackpad": waiting for the gesture
    private var listeningBanner: some View {
        HStack(spacing: 12) {
            Circle().fill(Theme.current.accent).frame(width: 9, height: 9)
                .opacity(pulse ? 1 : 0.25)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }
                .onDisappear { pulse = false }
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Perform the gesture on the trackpad now", "בצע עכשיו את המחווה על משטח המגע"))
                    .font(.system(size: 13.5, weight: .semibold))
                Text(L("Swipe, pinch, tap or rotate. It's recognized automatically.", "החלקה, צביטה, הקשה או סיבוב. היא תזוהה אוטומטית."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("Cancel", "ביטול")) { model.cancelCapture(); capturing = false }
                .buttonStyle(.warm)
        }
        .padding(12)
        .card(selected: true, radius: 12)
    }

    /// Choosing a gesture from the list fills the window, in the same cards as everywhere else
    private var gesturePickerPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                sectionTitle(L("Choose a gesture", "בחירת מחווה"))
                Spacer()
                if !capturing {
                    Button { startCapture() } label: {
                        Label(L("Detect on Trackpad", "זיהוי ממשטח המגע"), systemImage: "hand.point.up.left")
                    }
                    .buttonStyle(.warm)
                    Button(action: startNewGesture) {
                        Label(L("Custom Gesture", "מחווה אישית"), systemImage: "scribble")
                    }
                    .buttonStyle(.warm)
                }
                if gesture != nil {
                    Button {
                        stopListening()
                        showGesturePicker = false
                    } label: {
                        Label(L("Back", "חזרה"), systemImage: Lang.direction == .rightToLeft ? "chevron.right" : "chevron.left")
                    }
                    .buttonStyle(.warm)
                }
            }
            if capturing { listeningBanner }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
                ForEach(gesturePickerCategories) { category in
                    let selected = selectedGestureCategory == category.id
                    let t = Theme.current
                    Button { selectedGestureCategory = category.id } label: {
                        Text(category.title)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.white : t.text)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(selected ? t.accent : t.cardBg, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? .clear : t.cardStroke, lineWidth: 0.75))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            ScrollView {
                LazyVGrid(columns: cardColumns, spacing: 12) {
                    ForEach(gesturePickerOptions, id: \.id) { option in
                        gestureOptionCard(option)
                    }
                }
                .padding(4)
            }
            .padding(-4)
            .frame(maxHeight: .infinity)
        }
        .confirmationDialog(L("Delete this custom gesture?", "למחוק את המחווה האישית?"),
                            isPresented: Binding(get: { customToDelete != nil }, set: { if !$0 { customToDelete = nil } }),
                            presenting: customToDelete) { c in
            Button(L("Delete", "מחק"), role: .destructive) { deleteCustom(c) }
        } message: { _ in
            Text(L("Its actions in every app are deleted too.", "גם הפעולות שלה בכל האפליקציות יימחקו."))
        }
    }

    private func gestureOptionCard(_ option: Gesture) -> some View {
        let selected = gesture == option
        return Button {
            model.cancelCapture()
            capturing = false
            gesture = option
            showGesturePicker = false
        } label: {
            VStack(spacing: 10) {
                AnimatedTrackpad(gesture: option, animate: false)
                    .frame(width: 60, height: 40)
                    .padding(.top, 4)
                Text(option.displayTitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .card(selected: selected, radius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.displayTitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if selectedGestureCategory == "custom",
               let custom = model.customStore.items.first(where: { $0.gesture == option }) {
                Button(L("Delete Custom Gesture", "מחק מחווה אישית"), systemImage: "trash", role: .destructive) {
                    customToDelete = custom
                }
            }
        }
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

    /// Once the user moves on to choosing an action, scrolling or tapping there must not be taken as the gesture
    private func stopListening() {
        guard capturing, gesture == nil else { return }
        model.cancelCapture()
        capturing = false
    }

    private func startCapture() {
        capturing = true
        model.captureNextGesture { g in
            gesture = g
            capturing = false
            showGesturePicker = false
        }
    }

    // MARK: Creating a new gesture by recording

    private func startNewGesture() {
        showGesturePicker = false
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

    /// The tabs and a compact search share one row
    private var actionTabsRow: some View {
            HStack(spacing: 6) {
                ForEach(ActionCategory.allCases.filter { $0 != .appMenu || !isGlobal }) { category in
                    categoryChip(category)
                }
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField(L("Search actions", "חיפוש פעולה"), text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("Clear", "נקה"))
                    }
                }
                .padding(.horizontal, 10)
                .frame(width: 190, height: 30)
                .formBox(radius: 15)
                .help(isGlobal ? L("Search all actions", "חיפוש בכל הפעולות")
                               : L("Search all actions, including \(app.name)'s menus", "חיפוש בכל הפעולות, כולל התפריטים של \(app.name)"))
            }
    }

    private var actionContent: some View {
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
                            recordShortcutCard
                            basicList(Array(BasicActions.all.dropFirst(5)), title: L("Or pick a ready one", "או בחירה מקיצור מוכן"))
                            suggestionList
                        case .appMenu:
                            moreSection
                        }
                    }
                    if isGlobal && actionCategory != .system {
                        Text(L("The action runs in the active app if it supports the shortcut.", "הפעולה תתבצע באפליקציה הפעילה אם היא תומכת בקיצור."))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.top, 2)
    }

    private func categoryChip(_ category: ActionCategory) -> some View {
        let selected = query.isEmpty && actionCategory == category
        let t = Theme.current
        return Button { actionCategory = category; query = "" } label: {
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

    private let cardColumns = [GridItem(.adaptive(minimum: 168), spacing: 12)]

    /// The main action of the Shortcuts tab: press any key combination and the gesture will send it
    private var recordShortcutCard: some View {
        let t = Theme.current
        return HStack(spacing: 14) {
            Image(systemName: "keyboard")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(t.accent)
                .frame(width: 36, height: 36)
                .background(t.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(recordingKey ? L("Press the shortcut now…", "הקש עכשיו את הקיצור…") : L("Record a Shortcut", "הקלטת קיצור"))
                    .font(.system(size: 15, weight: .semibold))
                Text(recordingKey ? L("Press Esc to cancel", "Esc לביטול")
                                  : L("Press any key combination, and the gesture will send it", "הקש צירוף מקשים כלשהו, והמחווה תשלח אותו"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(recordingKey ? L("Stop", "עצור") : L("Record", "הקלט")) {
                recordingKey ? stopKeyRecord() : startKeyRecord()
            }
            .buttonStyle(.warmProminent)
            .controlSize(.large)
        }
        .padding(11)
        .card(selected: recordingKey, radius: 14)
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


    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 2)
    }

    private func basicList(_ actions: [BasicAction], title: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { sectionHeader(title) }
            LazyVGrid(columns: cardColumns, spacing: 12) {
                ForEach(actions) { b in
                    ActionCard(symbol: b.symbol, title: b.title, keys: b.keyLabel,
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
            LazyVGrid(columns: cardColumns, spacing: 12) {
                ForEach(MediaKey.allCases, id: \.rawValue) { k in
                    ActionCard(symbol: k.symbol, title: k.title, height: 92, selected: action?.mediaKey == k) { action = k.action }
                }
            }
        }
    }

    private var suggestionList: some View {
        let suggestions = ShortcutSuggestions.common + ShortcutSuggestions.appSpecific(bundleID: app.bundleID)
        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader(isGlobal ? L("Useful shortcuts", "קיצורים שימושיים") : L("Suggested for \(app.name)", "מומלצים ל־\(app.name)"))
            LazyVGrid(columns: cardColumns, spacing: 12) {
                ForEach(suggestions) { item in
                    ActionCard(symbol: "command", title: item.name, detail: item.detail, keys: item.keyLabel, height: 140,
                               selected: action?.shortcutName == item.name) {
                        action = item.action; shortcutName = item.name
                    }
                }
            }
        }
    }

    /// The app's menu items, grouped under the menu they come from
    private var menuGroups: [MenuGroup] {
        var groups: [MenuGroup] = []
        for (i, e) in entries.prefix(300).enumerated() {
            if let last = groups.last, last.title == e.section {
                groups[groups.count - 1].items.append(IndexedEntry(id: i, entry: e))
            } else {
                groups.append(MenuGroup(id: i, title: e.section, items: [IndexedEntry(id: i, entry: e)]))
            }
        }
        return groups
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
                    .buttonStyle(.warm)
            }
        case .empty:
            VStack(alignment: .leading, spacing: 8) {
                Text(L("No actions found. Make sure Accessibility permission is granted and the app is open.", "לא נמצאו פעולות. ודא שאישור הנגישות ניתן, ושהאפליקציה פתוחה."))
                    .foregroundStyle(.secondary)
                Button(L("Try Again", "נסה שוב")) { loadMenu() }
            }
        case .loaded:
            VStack(alignment: .leading, spacing: 18) {
                ForEach(menuGroups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title)
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 2)
                        LazyVGrid(columns: cardColumns, spacing: 10) {
                            ForEach(group.items) { item in
                                ActionCard(title: item.entry.title, keys: item.entry.shortcut, height: 78,
                                           selected: action?.kind == .menu && action?.menuPath == item.entry.path) { pickMenu(item.entry) }
                            }
                        }
                    }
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
                    .buttonStyle(.warm)
            }
        } else {
            LazyVGrid(columns: cardColumns, spacing: 12) {
                ForEach(Array(hits.enumerated()), id: \.offset) { _, h in
                    ActionCard(symbol: h.symbol, title: h.title, detail: h.detail, keys: h.label, height: 128,
                               selected: h.selected, pick: h.pick)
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

private struct IndexedEntry: Identifiable {
    let id: Int
    let entry: MenuEntry
}

private struct MenuGroup: Identifiable {
    let id: Int
    let title: String
    var items: [IndexedEntry]
}
