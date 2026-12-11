import AppKit
import ApplicationServices
import Observation

/// App state: listening for gestures, the active app, permissions and running actions.
@MainActor
@Observable
final class AppModel {
    var addAppRequest = 0
    var frontAppName = "—"
    var lastGesture = L("No gesture detected yet", "עדיין לא זוהתה מחווה")
    var detectedCount = 0
    var listening = false
    var paused = false
    var accessibilityOK = false
    var inputMonitoringOK = false
    /// Whether the trackpad itself is being read (three/four-finger gestures, taps, corners, custom gestures)
    var trackpadOK = true
    /// A short message shown at the top of the main window for a few seconds (e.g. after saving a gesture)
    var notice: String?
    @ObservationIgnored private var noticeTimer: Timer?

    /// Shows a short message in the main window and hides it after `seconds`
    func showNotice(_ text: String, seconds: TimeInterval = 8) {
        notice = text
        noticeTimer?.invalidate()
        noticeTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.notice = nil }
        }
    }

    let store = AppStore()
    let customStore = CustomGestureStore()

    @ObservationIgnored private let detector = GestureDetector()
    @ObservationIgnored private var frontApp: NSRunningApplication?
    @ObservationIgnored private var captureHandler: ((Gesture) -> Void)?
    @ObservationIgnored private var strokeHandler: ((Stroke) -> Void)?
    @ObservationIgnored private var lastCustomTime: TimeInterval = 0
    @ObservationIgnored private var started = false

    enum PermissionPane { case accessibility, input }

    func start() {
        guard !started else { return }
        started = true

        // A global entry ("All Apps") always exists
        store.ensureGlobal()

        // Do not show a permission prompt automatically on every launch. The user opens settings
        // through the UI, and the check refreshes when returning to the app.
        refreshPermissions()

        frontApp = NSWorkspace.shared.frontmostApplication
        if frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier { frontApp = nil }
        frontAppName = frontApp?.localizedName ?? "—"

        detector.onGesture = { [weak self] gesture in
            MainActor.assumeIsolated { self?.gestureDetected(gesture) }
        }

        // Edge slides and custom gestures come from the stroke engine
        StrokeEngine.shared.onGesture = { [weak self] gesture in
            MainActor.assumeIsolated { self?.gestureDetected(gesture) }
        }
        StrokeEngine.shared.onStroke = { [weak self] stroke in
            MainActor.assumeIsolated { self?.strokeHandler?(stroke) }
        }
        refreshEngine()

        // Updates only when switching apps, with no background polling
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activeAppChanged(app) }
        }

        // When returning to the window (e.g. after granting permission in System Settings), re-check permissions and try to start again
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        }

        // When leaving the settings window, update the engine with the current setup
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshEngine() }
        }

        // After system sleep macOS re-creates the trackpad device, so the old multitouch
        // connection and event tap go stale: touches still arrive but actions stop firing.
        // Release them before sleep and reconnect after wake (same as toggling listening off and on).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }

        detector.start()
        listening = detector.isListening
    }

    @ObservationIgnored private var wakeGeneration = 0

    private func willSleep() {
        wakeGeneration += 1
        DebugLog.write(L("System going to sleep, releasing the trackpad", "המחשב נכנס לשינה, משחרר את משטח המגע"))
        detector.stop()
    }

    private func didWake() {
        wakeGeneration += 1
        let generation = wakeGeneration
        detector.stop()
        DebugLog.write(L("System woke up, reconnecting to the trackpad", "המחשב התעורר, מתחבר מחדש למשטח המגע"))
        // The trackpad may not be ready the instant the system wakes, so reconnect after a short
        // delay, and once more a bit later in case the first attempt caught it too early.
        for delay in [1.0, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, generation == self.wakeGeneration, !self.paused else { return }
                    self.detector.stop()
                    self.detector.start()
                    self.listening = self.detector.isListening
                    DebugLog.write(L("Reconnected after wake (\(Int(delay)) s): listening=\(self.listening)", "התחבר מחדש אחרי התעוררות (\(Int(delay)) ש׳): האזנה=\(self.listening)"))
                }
            }
        }
    }

    /// Updates the stroke engine: which custom gestures exist, and whether an edge slide is set up
    func refreshEngine() {
        var mapped: [String: Set<String>] = [:]
        for app in store.apps {
            let ids = Set(app.mappings.map { $0.gestureID })
            for bundleID in [app.bundleID] + app.linked.map({ $0.bundleID }) {
                mapped[bundleID, default: []].formUnion(ids)
            }
        }
        StrokeEngine.shared.configure(customs: customStore.items, mappedByApp: mapped)
        StrokeEngine.shared.setFrontApp(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
    }

    private func activeAppChanged(_ app: NSRunningApplication?) {
        guard let app else { return }
        StrokeEngine.shared.setFrontApp(app.bundleIdentifier ?? "")
        if app.bundleIdentifier == Bundle.main.bundleIdentifier {
            frontApp = nil
            frontAppName = "—"
            return
        }
        frontApp = app
        frontAppName = app.localizedName ?? "—"
    }

    private func becameActive() {
        refreshPermissions()
        if !paused { detector.start() }
        listening = !paused && detector.isListening
    }

    private func refreshPermissions() {
        accessibilityOK = AXIsProcessTrusted() && CGPreflightPostEventAccess()
        inputMonitoringOK = CGPreflightListenEventAccess()
    }

    /// A custom gesture or edge slide runs immediately. A regular gesture waits a moment,
    /// to avoid clashing with a custom gesture that claimed the same motion.
    private func gestureDetected(_ g: Gesture) {
        let now = ProcessInfo.processInfo.systemUptime
        if g.kind == "custom" || g.kind == "slide" {
            lastCustomTime = now
            process(g)
        } else if g.kind == "edge", now - detector.lastMouseDown < 0.8 {
            // A mouse button went down during the swipe: it was a click or a drag, not a gesture
            DebugLog.write("\(g.id) · ignored, a click happened during the swipe")
        } else if g.fingers != 2 || g.kind == "tap" {
            // Three/four-finger and one-finger gestures are checked against custom gestures
            // on the same trackpad frame, so they can run right away
            process(g)
        } else {
            // Two-finger swipes, pinches and rotations come from system events, separately from
            // the trackpad reading. Wait a moment in case a custom gesture claimed the same motion.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if ProcessInfo.processInfo.systemUptime - self.lastCustomTime < 0.4 { return }
                    self.process(g)
                }
            }
        }
    }

    private func process(_ g: Gesture) {
        detectedCount += 1

        // While creating a new gesture, no action is run
        if strokeHandler != nil { return }

        // Recording a known gesture from the setup window
        if let handler = captureHandler {
            captureHandler = nil
            handler(g)
            return
        }
        // When this app's window is frontmost, no actions run, but the detected gesture is shown
        if NSApp.isActive {
            lastGesture = L("\(g.displayTitle) · detected (not run while the Gestures window is frontmost)", "\(g.displayTitle) · זוהתה (לא מבוצעת כשחלון המחוות בחזית)")
            DebugLog.write(L("\(g.id) · Gestures window is frontmost, not run", "\(g.id) · חלון המחוות בחזית, לא מבוצעת"))
            return
        }
        // The frontmost app is checked at the moment of the gesture, so global gestures
        // also apply to apps installed or opened later, not only to apps known in advance
        let current = NSWorkspace.shared.frontmostApplication
        let live = current?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : current
        if let live, live != frontApp { activeAppChanged(live) }
        guard let app = live ?? frontApp else {
            lastGesture = L("\(g.displayTitle) · frontmost app not recognized", "\(g.displayTitle) · האפליקציה שבחזית לא מזוהה")
            DebugLog.write(L("\(g.id) · frontmost app not recognized", "\(g.id) · האפליקציה שבחזית לא מזוהה"))
            return
        }
        // An app without a bundle ID still gets the global gestures
        let id = app.bundleIdentifier ?? ""
        // First the app's own setup, otherwise the global one
        guard let action = store.effectiveAction(bundleID: id, gestureID: g.id) else {
            lastGesture = L("\(g.displayTitle) · \(frontAppName) · no action set up", "\(g.displayTitle) · \(frontAppName) · אין פעולה מוגדרת")
            DebugLog.write(L("\(g.id) · \(id) · no action set up", "\(g.id) · \(id) · אין פעולה מוגדרת"))
            return
        }
        lastGesture = "\(g.displayTitle) · \(frontAppName) ← \(action.title)"
        DebugLog.write("\(g.id) · \(id) · \(action.kind.rawValue) \"\(action.title)\" key=\(action.keyCode) flags=\(action.flags) accessibility=\(AXIsProcessTrusted()) post=\(CGPreflightPostEventAccess())")

        // System actions: volume, brightness, music
        if let key = action.mediaKey {
            MediaKeys.post(key)
            return
        }

        switch action.kind {
        case .menu:
            let ok = MenuReader.press(pid: app.processIdentifier, path: action.menuPath)
            DebugLog.write(L("Menu item click: \(ok ? "succeeded" : "failed")", "לחיצה על פריט תפריט: \(ok ? "הצליחה" : "נכשלה")"))
        case .shortcut:
            ActionRunner.run(action, bundleID: id)
        }
    }

    // MARK: Actions from the window

    func setPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        if paused {
            detector.stop()
            captureHandler = nil
        } else {
            detector.start()
        }
        listening = !paused && detector.isListening
    }

    func captureNextGesture(_ handler: @escaping (Gesture) -> Void) {
        if paused { setPaused(false) }
        captureHandler = handler
    }

    func cancelCapture() { captureHandler = nil }

    /// Creating a new gesture: every gesture performed on the trackpad is routed to the recorder
    func captureStrokes(_ handler: @escaping (Stroke) -> Void) {
        if paused { setPaused(false) }
        strokeHandler = handler
        StrokeEngine.shared.setRecording(true)
    }

    func cancelStrokeCapture() {
        strokeHandler = nil
        StrokeEngine.shared.setRecording(false)
    }

    func removeApp(_ bundleID: String) {
        store.removeApp(bundleID)
        refreshEngine()
    }

    func openSettings(_ pane: PermissionPane) {
        let name = pane == .accessibility ? "Privacy_Accessibility" : "Privacy_ListenEvent"
        // The permission request happens only after an explicit user click, not on every launch.
        if pane == .accessibility {
            if !AXIsProcessTrusted() {
                let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
            }
            if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        } else if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Restarts the app (sometimes required after granting Input Monitoring)
    func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--show-window"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
        }
    }
}
