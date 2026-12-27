import AppKit
import ApplicationServices
import Observation
import ServiceManagement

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
    /// An optional link shown with the notice (e.g. "What's New" after an update)
    var noticeLink: NoticeLink?
    struct NoticeLink: Equatable {
        let title: String
        let url: URL
    }
    @ObservationIgnored private var noticeTimer: Timer?
    /// Goes up by one whenever the app stops a gesture capture or recording by itself
    /// (pausing from the menu), so an open edit window can reset its state
    var captureInterrupted = 0
    /// Whether the app is registered to open at login (System Settings > General > Login Items)
    private(set) var openAtLogin = false
    /// Whether the user already answered the one-time "open at login?" offer
    private(set) var openAtLoginAnswered = UserDefaults.standard.bool(forKey: AppModel.openAtLoginAnsweredKey)
    static let openAtLoginAnsweredKey = "openAtLoginOfferAnswered"

    /// Shows a short message in the main window and hides it after `seconds`
    func showNotice(_ text: String, seconds: TimeInterval = 8) {
        showNotice(text, seconds: seconds, link: nil)
    }

    /// Shows a short message with a link button (e.g. "What's New")
    func showNotice(_ text: String, seconds: TimeInterval, link: NoticeLink?) {
        notice = text
        noticeLink = link
        noticeTimer?.invalidate()
        noticeTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideNotice() }
        }
    }

    func hideNotice() {
        noticeTimer?.invalidate()
        notice = nil
        noticeLink = nil
    }

    let store = AppStore()
    let customStore = CustomGestureStore()
    let excluded = ExcludedAppsStore()

    @ObservationIgnored private let detector = GestureDetector()
    @ObservationIgnored private var frontApp: NSRunningApplication?
    @ObservationIgnored private var captureHandler: ((Gesture) -> Void)?
    @ObservationIgnored private var strokeHandler: ((Stroke) -> Void)?
    @ObservationIgnored private var lastCustomTime: TimeInterval = 0
    @ObservationIgnored private var started = false
    /// True while a capture or recording has lifted a pause that the user set. The pause comes back when it ends.
    @ObservationIgnored private var pauseAfterCapture = false
    /// When the display last woke up (system uptime). The touch that woke it is not taken as a gesture.
    @ObservationIgnored private var screensWokeAt: TimeInterval = -10

    enum PermissionPane { case accessibility, input }

    /// The trackpad status, for the diagnostic log
    var trackpadStatus: TrackpadStatus { detector.trackpadStatus }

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

        // When leaving the settings window, update the engine with the current setup.
        // A capture or recording in progress is left running (as before), because the edit window
        // does not yet reset itself when it is stopped from outside.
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
        // The touch that wakes the display is not a gesture
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensWokeAt = ProcessInfo.processInfo.systemUptime }
        }

        detector.start()
        updateListening()
    }

    /// Updates what the window and the menu show about listening, from the detector itself
    func updateListening() {
        listening = !paused && detector.isListening
        trackpadOK = detector.trackpadStatus.isOK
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
                    self.updateListening()
                    DebugLog.write(L("Reconnected after wake (\(Int(delay)) s): listening=\(self.listening) trackpad=\(self.detector.trackpadStatus)",
                                     "התחבר מחדש אחרי התעוררות (\(Int(delay)) ש׳): האזנה=\(self.listening) משטח מגע=\(self.detector.trackpadStatus)"))
                }
            }
        }
    }

    /// Updates the stroke engine: which custom gestures exist, and whether an edge slide is set up
    func refreshEngine() {
        var mapped: [String: Set<String>] = [:]
        for app in store.apps {
            // An action this version cannot run (saved by a newer version) does not claim the gesture
            let ids = Set(app.mappings.filter { $0.action.isRunnable }.map { $0.gestureID })
            for bundleID in [app.bundleID] + app.linked.map({ $0.bundleID }) {
                mapped[bundleID, default: []].formUnion(ids)
            }
        }
        StrokeEngine.shared.configure(customs: customStore.items, mappedByApp: mapped, excluded: excluded.ids)
        // One source for the frontmost app: the one set by the app-switch notification.
        // Reading frontmostApplication here can still return this app while switching away from it.
        let front = NSApp.isActive ? (Bundle.main.bundleIdentifier ?? "") : (frontApp?.bundleIdentifier ?? "")
        StrokeEngine.shared.setFrontApp(front)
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
        updateListening()
    }

    private func refreshPermissions() {
        accessibilityOK = AXIsProcessTrusted() && CGPreflightPostEventAccess()
        inputMonitoringOK = CGPreflightListenEventAccess()
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// A custom gesture or edge slide runs immediately. A regular gesture waits a moment,
    /// to avoid clashing with a custom gesture that claimed the same motion.
    private func gestureDetected(_ g: Gesture) {
        let now = ProcessInfo.processInfo.systemUptime
        if g.kind == "custom" || g.kind == "slide" {
            lastCustomTime = now
            process(g)
            // Again after running it, in case running it took a while and a two-finger gesture is waiting
            lastCustomTime = ProcessInfo.processInfo.systemUptime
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

    /// Why actions must not run right now (screen locked, another user's session, the display just woke), or nil
    private func sessionBlockReason() -> String? {
        // Do not run actions while the screen is locked
        if let info = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if (info["CGSSessionScreenIsLocked"] as? Bool) == true { return "screen is locked" }
            if let onConsole = info[kCGSessionOnConsoleKey] as? Bool, !onConsole { return "session is not active" }
        }
        if ProcessInfo.processInfo.systemUptime - screensWokeAt < 0.5 { return "display just woke up" }
        return nil
    }

    private func process(_ g: Gesture, afterHiding: Bool = false) {
        if !afterHiding { detectedCount += 1 }
        trackpadOK = detector.trackpadStatus.isOK

        if let reason = sessionBlockReason() {
            DebugLog.write("\(g.id) · not run: \(reason)")
            return
        }

        // While creating a new gesture, no action is run
        if strokeHandler != nil { return }

        // Recording a known gesture from the setup window
        if let handler = captureHandler {
            captureHandler = nil
            handler(g)
            captureEnded()
            return
        }
        trackpadOK = detector.trackpadStatus.isOK

        // While one of this app's windows is in front, no actions run (a shortcut would go to this app),
        // but the detected gesture is shown
        if NSApp.isActive {
            let shown = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
            if !shown.isEmpty {
                let key = NSApp.keyWindow
                if key is MainWindow || key?.sheetParent is MainWindow || (key == nil && shown.contains { $0 is MainWindow }) {
                    lastGesture = L("\(g.displayTitle) · detected. To try it, switch to another app.",
                                    "\(g.displayTitle) · זוהתה. כדי לנסות, עבור לאפליקציה אחרת.")
                    DebugLog.write("\(g.id) · Gestures window is frontmost, not run")
                } else {
                    // Another window of this app, e.g. "About" or an update window
                    lastGesture = L("\(g.displayTitle) · detected, not run while a Gestures window is in front",
                                    "\(g.displayTitle) · זוהתה, לא מבוצעת כשחלון של מחוות בחזית")
                    DebugLog.write("\(g.id) · a Gestures window is frontmost, not run")
                }
                return
            }
            // Active with no window (e.g. right after "About" was closed): step back so the previous app
            // is in front again, then run the gesture there
            if !afterHiding {
                NSApp.hide(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    MainActor.assumeIsolated { self?.process(g, afterHiding: true) }
                }
            } else {
                DebugLog.write("\(g.id) · Gestures is still the active app, not run")
            }
            return
        }
        // The frontmost app is checked at the moment of the gesture, so global gestures
        // also apply to apps installed or opened later, not only to apps known in advance
        let current = NSWorkspace.shared.frontmostApplication
        let live = current?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : current
        if let live {
            if live != frontApp { activeAppChanged(live) }
            // Keep the stroke engine on the same app, even if a notification was missed
            StrokeEngine.shared.setFrontApp(live.bundleIdentifier ?? "")
        }
        guard let app = live ?? frontApp else {
            lastGesture = L("\(g.displayTitle) · frontmost app not recognized", "\(g.displayTitle) · האפליקציה שבחזית לא מזוהה")
            DebugLog.write(L("\(g.id) · frontmost app not recognized", "\(g.id) · האפליקציה שבחזית לא מזוהה"))
            return
        }
        // An app without a bundle ID still gets the global gestures
        let id = app.bundleIdentifier ?? ""
        let appName = app.localizedName ?? frontAppName
        // First the app's own setup, otherwise the global one (unless the app is excluded from it)
        let isExcluded = excluded.contains(id)
        guard let action = store.effectiveAction(bundleID: id, gestureID: g.id, useGlobal: !isExcluded) else {
            if isExcluded, store.action(bundleID: globalAppID, gestureID: g.id) != nil {
                lastGesture = L("\(g.displayTitle) · \(appName) · not run, excluded from All Apps",
                                "\(g.displayTitle) · \(appName) · לא בוצעה, מוחרגת מ\"כל האפליקציות\"")
                DebugLog.write("\(g.id) · \(id) · not run: excluded from All Apps")
                return
            }
            lastGesture = L("\(g.displayTitle) · \(appName) · no action set up", "\(g.displayTitle) · \(appName) · אין פעולה מוגדרת")
            DebugLog.write(L("\(g.id) · \(id) · no action set up", "\(g.id) · \(id) · אין פעולה מוגדרת"))
            return
        }
        // Permission can be removed while the app runs (e.g. after a macOS update). Without it nothing would happen.
        guard AXIsProcessTrusted() && CGPreflightPostEventAccess() else {
            accessibilityOK = false
            lastGesture = L("\(g.displayTitle) · not run: Accessibility permission is missing",
                            "\(g.displayTitle) · לא בוצעה: חסר אישור נגישות")
            DebugLog.write("\(g.id) · \(id) · not run: accessibility=\(AXIsProcessTrusted()) post=\(CGPreflightPostEventAccess())")
            return
        }
        lastGesture = "\(g.displayTitle) · \(appName) ← \(action.title)"
        DebugLog.write("\(g.id) · \(id) · \(action.kind.rawValue) \"\(action.title)\" key=\(action.keyCode) flags=\(action.flags)")

        // System actions: volume, brightness, music
        if let key = action.mediaKey {
            MediaKeys.post(key)
            return
        }

        switch action.kind {
        case .menu:
            let shown = lastGesture
            MenuReader.pressAsync(pid: app.processIdentifier, path: action.menuPath) { [weak self] ok in
                DebugLog.write(L("Menu item click: \(ok ? "succeeded" : "failed")", "לחיצה על פריט תפריט: \(ok ? "הצליחה" : "נכשלה")"))
                guard let self, !ok, self.lastGesture == shown else { return }
                self.lastGesture = L("\(g.displayTitle) · \(appName) · menu item not found",
                                     "\(g.displayTitle) · \(appName) · פריט התפריט לא נמצא")
            }
        case .shortcut:
            ActionRunner.run(action, bundleID: id)
        }
    }

    // MARK: Actions from the window

    func setPaused(_ value: Bool) {
        // The user decided: a pause lifted for a capture no longer needs to come back
        pauseAfterCapture = false
        applyPaused(value)
    }

    private func applyPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        if paused {
            detector.stop()
            interruptCaptures(reason: "paused")
        } else {
            detector.start()
        }
        updateListening()
    }

    /// Stops a capture or recording in progress, and tells an open edit window
    private func interruptCaptures(reason: String) {
        guard captureHandler != nil || strokeHandler != nil else { return }
        DebugLog.write("Gesture capture stopped: \(reason)")
        captureHandler = nil
        if strokeHandler != nil {
            strokeHandler = nil
            StrokeEngine.shared.setRecording(false)
        }
        captureInterrupted += 1
        captureEnded()
    }

    /// After a capture or recording ends, the pause it lifted comes back. Checked a moment later,
    /// because the edit window may start the next recording right away.
    private func captureEnded() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.pauseAfterCapture, self.captureHandler == nil, self.strokeHandler == nil else { return }
                self.pauseAfterCapture = false
                self.applyPaused(true)
            }
        }
    }

    /// Listening is needed to capture, even when paused. The pause comes back afterwards.
    private func resumeForCapture() {
        if paused {
            pauseAfterCapture = true
            applyPaused(false)
        }
    }

    func captureNextGesture(_ handler: @escaping (Gesture) -> Void) {
        resumeForCapture()
        captureHandler = handler
    }

    func cancelCapture() {
        guard captureHandler != nil else { return }
        captureHandler = nil
        captureEnded()
    }

    /// Creating a new gesture: every gesture performed on the trackpad is routed to the recorder
    func captureStrokes(_ handler: @escaping (Stroke) -> Void) {
        resumeForCapture()
        strokeHandler = handler
        StrokeEngine.shared.setRecording(true)
    }

    func cancelStrokeCapture() {
        strokeHandler = nil
        StrokeEngine.shared.setRecording(false)
        captureEnded()
    }

    /// Turns the gestures for all apps off in an app chosen by its file location
    func exclude(url: URL) {
        excluded.add(url: url)
        refreshEngine()
    }

    func setExcluded(_ bundleID: String, _ on: Bool) {
        if on, let app = store.app(bundleID) {
            excluded.add(bundleID: bundleID, name: app.name, path: app.path)
        } else if !on {
            excluded.remove(bundleID)
        }
        refreshEngine()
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

    // MARK: Open at login

    /// Offered once, after permissions are granted and at least one gesture is saved
    var shouldOfferOpenAtLogin: Bool {
        !openAtLoginAnswered && !openAtLogin && accessibilityOK
            && store.apps.contains { !$0.mappings.isEmpty }
    }

    /// The user's answer to the one-time offer. Registers only when the user chose to.
    func answerOpenAtLoginOffer(_ yes: Bool) {
        openAtLoginAnswered = true
        UserDefaults.standard.set(true, forKey: Self.openAtLoginAnsweredKey)
        if yes { setOpenAtLogin(true) }
    }

    /// Registers or unregisters the app as a login item. Shows a short message if it fails.
    func setOpenAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
            DebugLog.write("Open at login: \(on ? "on" : "off"), status=\(service.status.rawValue)")
            // Registered, but turned off earlier in System Settings: the user has to allow it there
            if on, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            DebugLog.write("Open at login \(on ? "on" : "off") failed: \(error.localizedDescription) status=\(service.status.rawValue)")
            if service.status == .requiresApproval {
                // macOS asks the user to approve it in System Settings
                SMAppService.openSystemSettingsLoginItems()
            } else {
                let alert = NSAlert()
                alert.messageText = on ? L("Couldn't turn on Open at Login", "לא ניתן להפעיל פתיחה בכניסה למחשב")
                                       : L("Couldn't turn off Open at Login", "לא ניתן לכבות פתיחה בכניסה למחשב")
                alert.informativeText = error.localizedDescription
                NSApp.activate()
                alert.runModal()
            }
        }
        openAtLogin = service.status == .enabled
        // Choosing it from the menu also counts as an answer to the offer
        if !openAtLoginAnswered {
            openAtLoginAnswered = true
            UserDefaults.standard.set(true, forKey: Self.openAtLoginAnsweredKey)
        }
    }

    /// Re-reads the login item state (it can be changed in System Settings)
    func refreshOpenAtLogin() {
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Restart

    /// Restarts the app (sometimes required after granting Input Monitoring).
    /// Quits only once the new copy has opened; otherwise stays open and explains.
    func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--show-window", AppDelegate.relaunchArgument]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, error in
            let failure = error?.localizedDescription ?? (app == nil ? "no app" : nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let failure {
                        DebugLog.write("Restart failed: \(failure)")
                        let alert = NSAlert()
                        alert.messageText = L("Couldn't restart the app", "לא ניתן להפעיל מחדש את האפליקציה")
                        alert.informativeText = L("Quit Gestures for macOS and open it again from the Applications folder.",
                                                  "צא ממחוות macOS ופתח אותה שוב מתיקיית היישומים.")
                        NSApp.activate()
                        alert.runModal()
                    } else {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }
}
