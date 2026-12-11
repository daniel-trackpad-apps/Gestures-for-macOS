import AppKit
import SwiftUI
import Sparkle
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSWindowDelegate {
    /// Passed to the new copy started by "Restart App", so it does not quit as a second copy
    nonisolated static let relaunchArgument = "--relaunched"
    /// Sent by a second copy that is quitting, so the running copy shows its window instead
    nonisolated static let showWindowNotification = Notification.Name("GesturesForMacOS.showWindow")
    private static let lastRunVersionKey = "lastRunVersion"

    /// Whether settings were already saved before this launch (checked before the model loads them).
    /// Versions before 2.5 did not record the last version that ran, so this tells an update from a first install.
    private let hadSettingsAtLaunch = FileManager.default.fileExists(
        atPath: AppPaths.support.appendingPathComponent("apps.json").path)
    private let model = AppModel()
    private var window: NSWindow?
    /// Automatic updates: checks the appcast once a day and offers new versions
    private var updater: SPUStandardUpdaterController!

    override init() {
        super.init()
        updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Never in the Dock (Info.plist LSUIElement); the window opens from the icon in the menu bar
        NSApp.setActivationPolicy(.accessory)
        // Menus, popovers, alerts and the confirmation capsule follow the app's look, not the system's dark mode
        NSApp.appearance = NSAppearance(named: Theme.current.dark ? .darkAqua : .aqua)
        NSApp.applicationIconImage = makeIcon()
        buildMainMenu()
        installMenuBarIcon()
        model.start()
        writeLaunchLine()

        // Another copy that was opened (and quit right away) asks this one to show its window
        DistributedNotificationCenter.default().addObserver(
            forName: Self.showWindowNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.showWindow() }
        }

        // Launches in the background so rebuilds and restarts don't pop the window up.
        // The window still opens when permissions are missing, or after a restart from inside the window.
        let needsSetup = !model.accessibilityOK || !model.inputMonitoringOK
        if needsSetup || CommandLine.arguments.contains("--show-window") { showWindow() }
        showUpdatedNoticeIfNeeded()
    }

    /// The first line of every run in the diagnostic log: version, system, permissions, trackpad
    private func writeLaunchLine() {
        let lang = Lang.isHebrew ? "he" : "en"
        DebugLog.writeHeader("=== Start \(SystemInfo.version) (\(SystemInfo.build)) · macOS \(SystemInfo.macOS) · \(SystemInfo.processor)"
            + " · lang=\(lang) · accessibility=\(AXIsProcessTrusted()) post=\(CGPreflightPostEventAccess())"
            + " input=\(CGPreflightListenEventAccess()) · listening=\(model.listening) trackpad=\(model.trackpadStatus)"
            + " · openAtLogin=\(model.openAtLogin)")
    }

    /// After an update (Sparkle relaunches the app quietly), open the window once and say so
    private func showUpdatedNoticeIfNeeded() {
        let defaults = UserDefaults.standard
        let current = SystemInfo.version
        let last = defaults.string(forKey: Self.lastRunVersionKey)
        if last != current { defaults.set(current, forKey: Self.lastRunVersionKey) }
        // No recorded version but saved settings: updated from a version before 2.5
        guard let previous = last ?? (hadSettingsAtLaunch ? "an earlier version" : nil), previous != current else { return }
        DebugLog.write("Updated from \(previous) to \(current)")
        showWindow()
        let notes = URL(string: "https://github.com/daniel-trackpad-apps/Gestures-for-macOS/releases/tag/v\(current)")
        model.showNotice(L("Updated to version \(current)", "עודכן לגרסה \(current)"), seconds: 20,
                         link: notes.map { AppModel.NoticeLink(title: L("What's New", "מה חדש"), url: $0) })
    }

    // Closing the window does not quit the app: gestures keep working
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Clicking the Dock icon reopens the window
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func showWindow() {
        if window == nil { window = makeWindow() }
        NSApp.unhide(nil)   // closing the window hides the app
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Closing the main window steps back, so the app that was in front before comes back to the front
    /// (and the next gesture runs there). Only when no other window of this app is still open.
    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let others = NSApp.windows.filter {
                    $0 !== closing && $0.sheetParent !== closing && $0.isVisible && $0.styleMask.contains(.titled)
                }
                if others.isEmpty && NSApp.isActive { NSApp.hide(nil) }
            }
        }
    }

    private func makeWindow() -> NSWindow {
        let w = MainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        w.title = L("Gestures for macOS", "מחוות macOS")
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: Theme.current.dark ? .darkAqua : .aqua)
        w.minSize = NSSize(width: 720, height: 600)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true

        // Translucent macOS-style (glass) background behind the content
        let effect = NSVisualEffectView()
        effect.material = .underWindowBackground
        effect.blendingMode = .behindWindow
        effect.state = .followsWindowActiveState

        let host = NSHostingView(rootView: ContentView(model: model))
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        w.contentView = effect

        w.delegate = self
        w.center()
        w.setFrameAutosaveName("MainWindow5")
        return w
    }

    // MARK: Main menu

    private func mi(_ title: String, _ action: Selector?, _ key: String = "",
                    mods: NSEvent.ModifierFlags = [.command], own: Bool = true) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { it.keyEquivalentModifierMask = mods }
        if own { it.target = self }
        return it
    }

    /// Opens a new GitHub issue with the version and system details filled in, and copies the end of the
    /// diagnostic log so it can be pasted into the report. Nothing personal goes into the address.
    @objc func sendFeedback() {
        let body = """
        **What did you try?**


        **What happened?**


        ---
        Version: \(SystemInfo.version) (\(SystemInfo.build))
        macOS: \(SystemInfo.macOS)
        Processor: \(SystemInfo.processor)
        """
        var components = URLComponents(string: "https://github.com/daniel-trackpad-apps/Gestures-for-macOS/issues/new")!
        components.queryItems = [URLQueryItem(name: "title", value: ""), URLQueryItem(name: "body", value: body)]

        let log = DebugLog.lastLines(50)
        if !log.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("```\n\(log)\n```", forType: .string)
            let alert = NSAlert()
            alert.messageText = L("Diagnostic details copied", "פרטי האבחון הועתקו")
            alert.informativeText = L("Paste them (⌘V) into the report. They may include names of apps you used, so delete anything you'd rather not share.",
                                      "הדבק אותם (⌘V) בדיווח. ייתכן שמופיעים בהם שמות של אפליקציות שהשתמשת בהן, ואפשר למחוק כל מה שלא רוצים לשתף.")
            alert.addButton(withTitle: L("Continue", "המשך"))
            NSApp.activate()
            alert.runModal()
        }
        if let url = components.url { NSWorkspace.shared.open(url) }
    }

    private func buildMainMenu() {
        let main = NSMenu()
        let name = L("Gestures for macOS", "מחוות macOS")

        @discardableResult
        func add(_ title: String, _ fill: (NSMenu) -> Void) -> NSMenu {
            let top = NSMenuItem()
            let menu = NSMenu(title: title)
            fill(menu)
            top.submenu = menu
            main.addItem(top)
            return menu
        }

        add(name) { m in
            m.addItem(mi(L("About \(name)", "אודות \(name)"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)), own: false))
            let check = NSMenuItem(title: L("Check for Updates…", "בדיקת עדכונים…"),
                                   action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
            check.target = updater
            m.addItem(check)
            m.addItem(.separator())
            m.addItem(mi(L("Settings…", "הגדרות…"), #selector(openSettingsWindow), ","))
            m.addItem(.separator())
            m.addItem(mi(L("Hide \(name)", "הסתר \(name)"), #selector(NSApplication.hide(_:)), "h", own: false))
            m.addItem(mi(L("Hide Others", "הסתר את האחרים"), #selector(NSApplication.hideOtherApplications(_:)), "h", mods: [.command, .option], own: false))
            m.addItem(mi(L("Show All", "הצג הכול"), #selector(NSApplication.unhideAllApplications(_:)), own: false))
            m.addItem(.separator())
            m.addItem(mi(L("Quit \(name)", "יציאה מ־\(name)"), #selector(NSApplication.terminate(_:)), "q", own: false))
        }

        add(L("File", "קובץ")) { m in
            m.addItem(mi(L("Add App", "הוסף אפליקציה"), #selector(addApp), "n"))
            m.addItem(.separator())
            m.addItem(mi(L("Close Window", "סגור חלון"), #selector(NSWindow.performClose(_:)), "w", own: false))
        }

        add(L("Edit", "עריכה")) { m in
            m.addItem(mi(L("Undo", "בטל"), Selector(("undo:")), "z", own: false))
            m.addItem(mi(L("Redo", "בצע שוב"), Selector(("redo:")), "z", mods: [.command, .shift], own: false))
            m.addItem(.separator())
            m.addItem(mi(L("Cut", "גזור"), #selector(NSText.cut(_:)), "x", own: false))
            m.addItem(mi(L("Copy", "העתק"), #selector(NSText.copy(_:)), "c", own: false))
            m.addItem(mi(L("Paste", "הדבק"), #selector(NSText.paste(_:)), "v", own: false))
            m.addItem(mi(L("Select All", "בחר הכול"), #selector(NSText.selectAll(_:)), "a", own: false))
        }

        add(L("Gestures", "מחוות")) { m in
            m.addItem(mi(L("Listen for Gestures", "האזנה למחוות"), #selector(toggleListening), "l"))
            m.addItem(.separator())
            m.addItem(mi(L("Accessibility Permission", "אישור נגישות"), #selector(openAccessibility)))
            m.addItem(mi(L("Input Monitoring Permission", "אישור ניטור קלט"), #selector(openInput)))
            m.addItem(.separator())
            let lang = NSMenuItem(title: L("Language", "שפה"), action: nil, keyEquivalent: "")
            let langMenu = NSMenu()
            langMenu.addItem(mi(L("Automatic (System Language)", "אוטומטי (שפת המערכת)"), #selector(setLanguage(_:))))
            langMenu.addItem(mi("English", #selector(setLanguage(_:))))
            langMenu.addItem(mi("עברית", #selector(setLanguage(_:))))
            for (item, code) in zip(langMenu.items, ["", "en", "he"]) { item.representedObject = code }
            lang.submenu = langMenu
            m.addItem(lang)
            m.addItem(.separator())
            m.addItem(mi(L("Restart App", "הפעל את האפליקציה מחדש"), #selector(relaunchApp)))
        }

        let windowMenu = add(L("Window", "חלון")) { m in
            m.addItem(mi(L("Zoom", "זום"), #selector(NSWindow.performZoom(_:)), own: false))
            m.addItem(.separator())
            m.addItem(mi(L("Bring All to Front", "הבא את כל החלונות לחזית"), #selector(NSApplication.arrangeInFront(_:)), own: false))
        }

        let helpMenu = add(L("Help", "עזרה")) { m in
            m.addItem(mi(L("Send Feedback…", "שליחת משוב…"), #selector(sendFeedback)))
            m.addItem(.separator())
            m.addItem(mi(L("Open Diagnostic Log", "פתח את יומן האבחון"), #selector(openDebugLog)))
        }

        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = helpMenu
        NSApp.mainMenu = main
    }

    // MARK: Menu bar icon (the app's only way in, since it is never in the Dock)

    private var statusItem: NSStatusItem?

    private func installMenuBarIcon() {
        let si = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        si.button?.image = menuBarImage(updateDot: false)
        let m = NSMenu()
        m.addItem(mi(L("Open Gestures Window", "פתח את חלון המחוות"), #selector(openSettingsWindow)))
        m.addItem(.separator())
        m.addItem(mi(L("Listen for Gestures", "האזנה למחוות"), #selector(toggleListening)))
        m.addItem(mi(L("Open at Login", "פתיחה בכניסה למחשב"), #selector(toggleOpenAtLogin)))
        let lang = NSMenuItem(title: L("Language", "שפה"), action: nil, keyEquivalent: "")
        let langMenu = NSMenu()
        langMenu.addItem(mi(L("Automatic (System Language)", "אוטומטי (שפת המערכת)"), #selector(setLanguage(_:))))
        langMenu.addItem(mi("English", #selector(setLanguage(_:))))
        langMenu.addItem(mi("עברית", #selector(setLanguage(_:))))
        for (item, code) in zip(langMenu.items, ["", "en", "he"]) { item.representedObject = code }
        lang.submenu = langMenu
        m.addItem(lang)
        m.addItem(.separator())
        let check = NSMenuItem(title: L("Check for Updates…", "בדיקת עדכונים…"),
                               action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        check.target = updater
        m.addItem(check)
        m.addItem(mi(L("Send Feedback…", "שליחת משוב…"), #selector(sendFeedback)))
        let more = NSMenuItem(title: L("More", "עוד"), action: nil, keyEquivalent: "")
        let moreMenu = NSMenu()
        moreMenu.addItem(mi(L("Accessibility Permission", "אישור נגישות"), #selector(openAccessibility)))
        moreMenu.addItem(mi(L("Input Monitoring Permission", "אישור ניטור קלט"), #selector(openInput)))
        moreMenu.addItem(mi(L("Open Diagnostic Log", "פתח את יומן האבחון"), #selector(openDebugLog)))
        moreMenu.addItem(mi(L("Restart App", "הפעל את האפליקציה מחדש"), #selector(relaunchApp)))
        more.submenu = moreMenu
        m.addItem(more)
        m.addItem(.separator())
        m.addItem(mi(L("Quit", "יציאה"), #selector(NSApplication.terminate(_:)), own: false))
        si.menu = m
        statusItem = si
    }

    /// The hand icon, with a small dot when an update is waiting
    private func menuBarImage(updateDot: Bool) -> NSImage? {
        guard let hand = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: L("Gestures", "מחוות")) else { return nil }
        guard updateDot else {
            hand.isTemplate = true
            return hand
        }
        let image = NSImage(size: hand.size, flipped: false) { rect in
            hand.draw(in: rect)
            let d = max(5, rect.width * 0.36)
            let dot = NSRect(x: rect.maxX - d, y: rect.maxY - d, width: d, height: d)
            // A thin gap around the dot, so it stands apart from the hand
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = L("Gestures, update available", "מחוות, יש עדכון")
        return image
    }

    // MARK: Updates waiting in the background

    private var updateMenuItems: [NSMenuItem] = []

    /// A scheduled update was found: mark the hand icon and add "Update Available…" to the top of its menu,
    /// instead of an update window hidden behind other apps
    fileprivate func showUpdateReminder(_ on: Bool) {
        statusItem?.button?.image = menuBarImage(updateDot: on)
        guard let menu = statusItem?.menu else { return }
        for item in updateMenuItems { menu.removeItem(item) }
        updateMenuItems = []
        guard on else { return }
        let item = NSMenuItem(title: L("Update Available…", "יש עדכון…"),
                              action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        item.target = updater
        let separator = NSMenuItem.separator()
        menu.insertItem(item, at: 0)
        menu.insertItem(separator, at: 1)
        updateMenuItems = [item, separator]
        DebugLog.write("Update available, shown in the menu bar")
    }

    @objc func openSettingsWindow() { showWindow() }
    @objc func addApp() { showWindow(); model.addAppRequest += 1 }
    @objc func toggleListening() { model.setPaused(!model.paused) }
    @objc func openAccessibility() { model.openSettings(.accessibility) }
    @objc func openInput() { model.openSettings(.input) }
    @objc func relaunchApp() { model.relaunch() }
    @objc func toggleOpenAtLogin() {
        model.refreshOpenAtLogin()
        model.setOpenAtLogin(!model.openAtLogin)
    }

    /// Changes the interface language and restarts the app so the whole interface switches
    @objc func setLanguage(_ sender: NSMenuItem) {
        let code = sender.representedObject as? String ?? ""
        if code.isEmpty { UserDefaults.standard.removeObject(forKey: Lang.overrideKey) }
        else { UserDefaults.standard.set(code, forKey: Lang.overrideKey) }
        model.relaunch()
    }

    /// Opens the log, creating it first if nothing was written yet
    @objc func openDebugLog() {
        let url = DebugLog.ensureExists()
        if !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleListening):
            // A check only when everything listens, a dash when on but not fully working
            model.updateListening()   // a trackpad may have been connected or removed since
            if model.paused { menuItem.state = .off }
            else { menuItem.state = model.listening && model.trackpadOK ? .on : .mixed }
        case #selector(toggleOpenAtLogin):
            model.refreshOpenAtLogin()
            menuItem.state = model.openAtLogin ? .on : .off
        case #selector(setLanguage(_:)):
            let current = UserDefaults.standard.string(forKey: Lang.overrideKey) ?? ""
            menuItem.state = (menuItem.representedObject as? String ?? "") == current ? .on : .off
        default: break
        }
        return true
    }

    /// Dock icon: a rounded square with a gradient and the hand
    private func makeIcon() -> NSImage {
        let cfg = NSImage.SymbolConfiguration(pointSize: 250, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        let symbol = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            let r = rect.insetBy(dx: 40, dy: 40)
            let path = NSBezierPath(roundedRect: r, xRadius: 110, yRadius: 110)
            NSGradient(starting: .systemBlue, ending: .systemIndigo)?.draw(in: path, angle: -90)
            if let s = symbol {
                let w = s.size.width, h = s.size.height
                s.draw(in: NSRect(x: (rect.width - w) / 2, y: (rect.height - h) / 2, width: w, height: h))
            }
            return true
        }
    }
}

// MARK: Sparkle: gentle reminders for an app without a Dock icon

extension AppDelegate: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// A scheduled update is shown right away only when Sparkle can bring it into focus.
    /// Otherwise the hand icon gets a dot and the menu offers it, instead of a window behind other apps.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate, !state.userInitiated else { return }
        MainActor.assumeIsolated { showUpdateReminder(true) }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { showUpdateReminder(false) }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { showUpdateReminder(false) }
    }
}

/// The main window. Its buttons (close, minimize, zoom) follow the interface language:
/// on the left in English, on the right in Hebrew, even when the system language is different.
final class MainWindow: NSWindow {
    override var windowTitlebarLayoutDirection: NSUserInterfaceLayoutDirection {
        Lang.isHebrew ? .rightToLeft : .leftToRight
    }
}
