import SwiftUI
import Carbon.HIToolbox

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
    /// The gesture that was selected before recording a new one, brought back if the recording is cancelled
    @State private var previousGesture: Gesture?
    /// Set when nothing arrived from the trackpad for a while after starting to detect or record
    @State private var nothingYet = false
    @State private var waitToken = UUID()
    /// Why the app's menus could not be read, when there is a specific reason
    @State private var menuNote: String?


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
                    if !action.isRunnable {
                        Text(GestureCard.newerVersionText).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    } else if let keys = ActionTitle.keys(in: action.title) {
                        KeyCaps(keys, size: 10.5)
                    } else {
                        Text(action.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        if action.shortcutName != nil, action.mediaKey == nil {
                            // A named shortcut: show the keys it sends too
                            KeyCaps(keysLabel(action), size: 10.5)
                        }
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
                    .disabled(gesture == nil || action == nil || rec != .idle)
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
        // Leaving the gesture list (by any way) stops detecting
        .onChange(of: showGesturePicker) { _, shown in if !shown { stopListening() } }
        // The app stopped a capture or recording itself (e.g. gestures were paused from the menu)
        .onChange(of: model.captureInterrupted) { _, _ in
            capturing = false
            if rec == .recording { cancelRecording() }
        }
        .onDisappear {
            model.cancelCapture()
            model.cancelStrokeCapture()
            stopKeyRecord()
            waitToken = UUID()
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
            // While recording a new gesture, the recording comes first, even if a gesture was selected before
            switch rec {
            case .recording: recordingView
            case .naming: namingView
            case .idle:
                if let g = gesture { selectedGestureView(g) }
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
                .foregroundStyle(Theme.current.accentText)
        } else if !isGlobal, !model.excluded.contains(app.bundleID), let ga = model.store.action(bundleID: globalAppID, gestureID: g.id) {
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if model.trackpadOK {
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
                } else {
                    noTrackpadText
                }
                Spacer()
                Button(L("Cancel", "ביטול")) { stopListening() }
                    .buttonStyle(.warm)
            }
            if model.trackpadOK {
                if nothingYet { nothingYetText(recording: false) }
                if !model.inputMonitoringOK {
                    // Two-finger gestures come from system events, which need Input Monitoring.
                    // The trackpad itself (three and four fingers, taps, corners) is read without it.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "info.circle").foregroundStyle(.secondary)
                        Text(L("Two-finger swipes, pinches and rotations need Input Monitoring permission. Three- and four-finger gestures work without it.",
                               "החלקה, צביטה וסיבוב בשתי אצבעות דורשים הרשאת ניטור קלט. מחוות בשלוש ובארבע אצבעות עובדות גם בלעדיה."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button(L("Open Input Monitoring", "פתיחת ניטור קלט")) { model.openSettings(.input) }
                            .buttonStyle(.warm)
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(12)
        .card(selected: true, radius: 12)
    }

    /// The trackpad is not being read (none connected, or the system part that reads it is missing)
    private var noTrackpadText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.current.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("No trackpad was found", "לא נמצא משטח מגע"))
                    .font(.system(size: 13.5, weight: .semibold))
                Text(L("Connect a trackpad and it's picked up automatically, or choose a gesture from the list.",
                       "חבר משטח מגע והוא יזוהה אוטומטית, או בחר מחווה מהרשימה."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Shown after 15 seconds without anything from the trackpad
    private func nothingYetText(recording: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("Nothing detected yet", "עדיין לא זוהתה מחווה"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.current.warning)
            Text(recording
                 ? L("Make sure your fingers are on the trackpad itself. Perform the gesture, then lift all your fingers.",
                     "ודא שהאצבעות על משטח המגע עצמו. בצע את המחווה, ואז הרם את כל האצבעות.")
                 : L("Make sure your fingers are on the trackpad itself and move a little more clearly. You can also choose the gesture from the list.",
                     "ודא שהאצבעות על משטח המגע עצמו ובצע תנועה קצת יותר ברורה. אפשר גם לבחור את המחווה מהרשימה."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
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
                        // Stops detecting and recording, so the next touch is not taken as a gesture
                        stopListening()
                        if rec != .idle { cancelRecording() }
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
        let conflict = SystemGestures.conflict(for: option)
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
                // Under the title, not over the drawing. The row is kept on every card so the grid stays even.
                SystemConflictTag(detail: conflict ?? "")
                    .opacity(conflict == nil ? 0 : 1)
                    .accessibilityHidden(conflict == nil)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .card(selected: selected, radius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(conflict == nil ? option.displayTitle
                            : L("\(option.displayTitle). macOS also uses this gesture.", "\(option.displayTitle). גם macOS משתמשת במחווה הזו."))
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
            if !model.trackpadOK {
                noTrackpadText
            } else {
                ProgressView(value: Double(samples.count), total: 3)
                Text(L("Captured \(samples.count) of 3", "נקלטו \(samples.count) מתוך 3")).font(.callout).foregroundStyle(.secondary)
                if nothingYet && samples.isEmpty { nothingYetText(recording: true) }
            }
            if !recMessage.isEmpty {
                // Theme.warning, not systemOrange (2.08:1 on a card): 5.92:1 in the warm look
                Text(recMessage).font(.callout).foregroundStyle(Theme.current.warning)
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

    /// Stops detecting a gesture: on Cancel, on Back, and once the user moves on to choosing an action
    /// (scrolling or tapping there must not be taken as the gesture). Also while a gesture is already selected.
    private func stopListening() {
        guard capturing else { return }
        model.cancelCapture()
        capturing = false
        waitToken = UUID()
        nothingYet = false
    }

    private func startCapture() {
        capturing = true
        startWaitHint()
        model.captureNextGesture { g in
            gesture = g
            capturing = false
            nothingYet = false
            waitToken = UUID()
            showGesturePicker = false
        }
    }

    /// After 15 seconds with nothing from the trackpad, a short hint is shown
    private func startWaitHint() {
        nothingYet = false
        let token = UUID()
        waitToken = token
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(15))
            guard waitToken == token else { return }
            if capturing || (rec == .recording && samples.isEmpty) { nothingYet = true }
        }
    }

    // MARK: Creating a new gesture by recording

    private func startNewGesture() {
        // Keep the gesture selected before, to bring it back if the recording is cancelled.
        // ("Try Again" while naming starts here too, and keeps the one kept the first time.)
        if rec == .idle { previousGesture = gesture }
        gesture = nil
        showGesturePicker = false
        model.cancelCapture()
        capturing = false
        samples = []
        recMessage = ""
        draft = nil
        rec = .recording
        startWaitHint()
        model.captureStrokes { s in handleStroke(s) }
    }

    private func handleStroke(_ s: Stroke) {
        // Something arrived from the trackpad: no "nothing detected" hint from now on
        nothingYet = false
        waitToken = UUID()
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
        previousGesture = nil
        gesture = g.gesture
    }

    private func cancelRecording() {
        model.cancelStrokeCapture()
        samples = []
        recMessage = ""
        draft = nil
        rec = .idle
        waitToken = UUID()
        nothingYet = false
        // Back to the gesture that was selected before (or to the list, if there was none)
        gesture = previousGesture
        previousGesture = nil
    }

    private func deleteCustom(_ c: CustomGesture) {
        model.customStore.remove(c.id)
        model.store.removeMappings(gestureID: c.gesture.id)
        model.refreshEngine()
        if gesture == c.gesture { gesture = nil }
        if previousGesture == c.gesture { previousGesture = nil }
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
                if !recordingKey, let recorded = recordedAction {
                    // The recorded keys, before saving
                    HStack(spacing: 6) {
                        Text(L("Recorded:", "הוקלט:"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        KeyCaps(keysLabel(recorded), size: 10.5)
                    }
                } else {
                    Text(recordingKey ? L("Press Esc to cancel", "Esc לביטול")
                                      : L("Press any key combination, and the gesture will send it", "הקש צירוף מקשים כלשהו, והמחווה תשלח אותו"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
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
                    current.title = value.isEmpty ? keysLabel(current) : value
                    action = current
                }
        }
    }

    /// The keys an action sends, for example ⌘1, F5 or ⌥⇧←
    private func keysLabel(_ a: GestureAction) -> String {
        ShortcutFormat.symbols(flags: a.flags) + KeyNames.name(a.keyCode)
    }

    private var suggestions: [ShortcutSuggestion] {
        ShortcutSuggestions.common + ShortcutSuggestions.appSpecific(bundleID: app.bundleID)
    }

    /// The selected action, if it is a shortcut the user recorded (not a ready-made one)
    private var recordedAction: GestureAction? {
        guard let a = action, a.kind == .shortcut, a.shortcutName != nil, a.mediaKey == nil,
              !suggestions.contains(where: { $0.name == a.shortcutName && $0.keyCode == a.keyCode && $0.flags == a.flags })
        else { return nil }
        return a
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

    /// How many menu items the Menu tab shows. Search covers all of them.
    private let menuLimit = 300

    /// The app's menu items, grouped under the menu they come from
    private var menuGroups: [MenuGroup] {
        var groups: [MenuGroup] = []
        for (i, e) in entries.prefix(menuLimit).enumerated() {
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
                Text(menuNote ?? L("The app isn't running right now. Launch it to read its actions.", "האפליקציה לא פתוחה כרגע. כדי לקרוא את הפעולות שלה צריך להפעיל אותה."))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("Launch and Read Actions", "הפעל וקרא את הפעולות")) { launchAndLoad() }
                    .buttonStyle(.warm)
            }
        case .empty:
            VStack(alignment: .leading, spacing: 8) {
                if !model.accessibilityOK {
                    Text(L("Reading \(app.name)'s menus needs Accessibility permission.", "כדי לקרוא את התפריטים של \(app.name) צריך הרשאת נגישות."))
                        .foregroundStyle(.secondary)
                    HStack {
                        Button(L("Open Accessibility", "פתיחת נגישות")) { model.openSettings(.accessibility) }
                            .buttonStyle(.warm)
                        Button(L("Try Again", "נסה שוב")) { loadMenu() }
                            .buttonStyle(.warm)
                    }
                } else {
                    Text(menuNote ?? L("No menu items were found in \(app.name). If it was just opened, it may still be loading. Try again in a moment.",
                                       "לא נמצאו פריטי תפריט ב־\(app.name). אם היא נפתחה עכשיו, ייתכן שהיא עדיין נטענת. נסה שוב בעוד רגע."))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(L("Try Again", "נסה שוב")) { loadMenu() }
                        .buttonStyle(.warm)
                }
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
                if entries.count > menuLimit {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        Text(L("Showing the first \(menuLimit) of \(entries.count) menu items. Use the search above to find the rest.",
                               "מוצגים \(menuLimit) הפריטים הראשונים מתוך \(entries.count). כדי למצוא את השאר, השתמש בחיפוש למעלה."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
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
        menuNote = nil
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

    /// Opens the app, then tries to read its menus every half second, for up to 5 seconds,
    /// since a large app takes a while before its menus are ready.
    private func launchAndLoad() {
        menuNote = nil
        guard FileManager.default.fileExists(atPath: app.path) else {
            menuState = .notRunning
            menuNote = L("\(app.name) wasn't found where it used to be. It may have been moved or deleted. Open it yourself, then try again.",
                         "\(app.name) לא נמצאה במקום שבו הייתה. ייתכן שהיא הועברה או נמחקה. פתח אותה בעצמך ונסה שוב.")
            return
        }
        menuState = .loading
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path),
                                           configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        let bundleID = app.bundleID
        Task { @MainActor in
            let deadline = Date().addingTimeInterval(5)
            var opened = false
            repeat {
                try? await Task.sleep(for: .seconds(0.5))
                guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { continue }
                opened = true
                let pid = running.processIdentifier
                let list = await Task.detached(priority: .userInitiated) { MenuReader.read(pid: pid) }.value
                if !list.isEmpty {
                    entries = list
                    menuState = .loaded
                    return
                }
            } while Date() < deadline
            entries = []
            if opened {
                menuState = .empty
                menuNote = L("\(app.name) opened, but its menus weren't ready within 5 seconds. Try again in a moment.",
                             "\(app.name) נפתחה, אבל התפריטים שלה לא היו מוכנים תוך 5 שניות. נסה שוב בעוד רגע.")
            } else {
                menuState = .notRunning
                menuNote = L("\(app.name) didn't open within 5 seconds. Try again, or open it yourself and come back.",
                             "\(app.name) לא נפתחה תוך 5 שניות. נסה שוב, או פתח אותה בעצמך וחזור לכאן.")
            }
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
            // A name the user typed for an earlier recording is kept when recording again.
            // A ready-made shortcut's name, or a name that was just the old keys, is not.
            let typed = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
            // Before 2.5 the automatic name was "Shortcut · ⌘C" / "קיצור · ⌘C"
            let legacyAuto = typed.hasPrefix("Shortcut · ") || typed.hasPrefix("קיצור · ")
            // An automatic name made in the other interface language (Space / רווח) is automatic too
            func isAuto(_ old: GestureAction) -> Bool {
                let k = keysLabel(old)
                return typed == k || typed == k.replacingOccurrences(of: "רווח", with: "Space")
                    || typed == k.replacingOccurrences(of: "Space", with: "רווח")
            }
            let keep = recordedAction.map { !typed.isEmpty && !isAuto($0) && !legacyAuto } ?? false
            let name = keep ? shortcutName : ""
            var recorded = GestureAction(kind: .shortcut, title: "", shortcutName: name, keyCode: event.keyCode, flags: flags)
            recorded.title = keep ? name : keysLabel(recorded)
            action = recorded
            shortcutName = name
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
            // Without a name, the shortcut is called by its keys (⌘1, F5, ⌥⇧←), which ActionTitle draws as keys
            named.shortcutName = clean.isEmpty ? keysLabel(a) : clean
            named.title = named.shortcutName!
            persist(g, named)
            return
        }
        persist(g, a)
    }

    private func persist(_ g: Gesture, _ a: GestureAction) {
        if let editing {
            model.store.updateMapping(app.bundleID, id: editing.id, gestureID: g.id, action: a)
        } else {
            model.store.setMapping(app.bundleID, gestureID: g.id, action: a)
        }
        model.refreshEngine()
        model.showNotice(L("Saved. To try it, switch to another app – gestures don't run while this window is in front.",
                           "נשמר. כדי לנסות, עבור לאפליקציה אחרת – מחוות לא פועלות כשהחלון הזה בחזית."))
        dismiss()
    }
}

/// Names of keys by their key code, for showing a recorded shortcut (⌘1, F5, ⌥⇧←).
/// Special keys come from a fixed table. Letters, digits and symbols are read from the user's
/// ASCII-capable keyboard layout (so a Hebrew layout still gives ⌘C and not ⌘ב), with the US layout as a fallback.
@MainActor
enum KeyNames {
    static func name(_ code: UInt16) -> String {
        if code == 49 { return L("Space", "רווח") }
        if let s = special[code] { return s }
        if let s = fromLayout(code) { return s }
        return ansi[code] ?? L("Key \(code)", "מקש \(code)")
    }

    private static let special: [UInt16: String] = [
        36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋", 71: "⌧",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    /// The US (ANSI) layout, used when the layout cannot be read
    private static let ansi: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
        12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P",
        37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 50: "`",
    ]

    private static func fromLayout(_ code: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { bytes -> OSStatus in
            guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !s.isEmpty, !s.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return s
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
