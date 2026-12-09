import AppKit
import SwiftUI
import Sparkle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let model = AppModel()
    private var window: NSWindow?
    /// Automatic updates: checks the appcast once a day and offers new versions
    private let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Never in the Dock (Info.plist LSUIElement); the window opens from the icon in the menu bar
        NSApp.setActivationPolicy(.accessory)
        // Menus, popovers, alerts and the confirmation capsule follow the app's look, not the system's dark mode
        NSApp.appearance = NSAppearance(named: Theme.current.dark ? .darkAqua : .aqua)
        NSApp.applicationIconImage = makeIcon()
        buildMainMenu()
        installMenuBarIcon()
        model.start()
        // Launches in the background so rebuilds and restarts don't pop the window up.
        // The window still opens when permissions are missing, or after a restart from inside the window.
        let needsSetup = !model.accessibilityOK || !model.inputMonitoringOK
        if needsSetup || CommandLine.arguments.contains("--show-window") { showWindow() }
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
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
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

    /// Opens the project's GitHub page for a new issue (bug report or idea)
    @objc func sendFeedback() {
        NSWorkspace.shared.open(URL(string: "https://github.com/daniel-trackpad-apps/Gestures-for-macOS/issues/new")!)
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
            m.addItem(mi(L("Show Gesture Confirmation", "הצג אישור כשמחווה מופעלת"), #selector(toggleHUD)))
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
        if let button = si.button {
            let img = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: L("Gestures", "מחוות"))
            img?.isTemplate = true
            button.image = img
        }
        let m = NSMenu()
        m.addItem(mi(L("Open Gestures Window", "פתח את חלון המחוות"), #selector(openSettingsWindow)))
        m.addItem(.separator())
        m.addItem(mi(L("Listen for Gestures", "האזנה למחוות"), #selector(toggleListening)))
        m.addItem(mi(L("Show Gesture Confirmation", "הצג אישור כשמחווה מופעלת"), #selector(toggleHUD)))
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

    @objc func openSettingsWindow() { showWindow() }
    @objc func addApp() { showWindow(); model.addAppRequest += 1 }
    @objc func toggleListening() { model.setPaused(!model.paused) }
    @objc func toggleHUD() { GestureHUD.enabled.toggle() }
    @objc func openAccessibility() { model.openSettings(.accessibility) }
    @objc func openInput() { model.openSettings(.input) }
    @objc func relaunchApp() { model.relaunch() }

    /// Changes the interface language and restarts the app so the whole interface switches
    @objc func setLanguage(_ sender: NSMenuItem) {
        let code = sender.representedObject as? String ?? ""
        if code.isEmpty { UserDefaults.standard.removeObject(forKey: Lang.overrideKey) }
        else { UserDefaults.standard.set(code, forKey: Lang.overrideKey) }
        model.relaunch()
    }
    @objc func openDebugLog() {
        let url = AppPaths.support.appendingPathComponent("debug.log")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleListening): menuItem.state = model.paused ? .off : .on
        case #selector(toggleHUD): menuItem.state = GestureHUD.enabled ? .on : .off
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

/// The main window. Its buttons (close, minimize, zoom) follow the interface language:
/// on the left in English, on the right in Hebrew, even when the system language is different.
final class MainWindow: NSWindow {
    override var windowTitlebarLayoutDirection: NSUserInterfaceLayoutDirection {
        Lang.isHebrew ? .rightToLeft : .leftToRight
    }
}
