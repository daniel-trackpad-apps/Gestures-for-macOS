import AppKit

/// An action a gesture performs: a keyboard shortcut, or clicking an item in the app's menu.
struct GestureAction: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case shortcut, menu }
    var kind: Kind
    var title: String
    var shortcutName: String? = nil
    var keyCode: UInt16 = 0
    var flags: UInt64 = 0
    var menuPath: [String] = []
}

struct Mapping: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var gestureID: String
    var action: GestureAction
}

/// Another app that shares all the gestures of an AppEntry (e.g. Chrome linked to Safari).
struct LinkedApp: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var path: String
    var id: String { bundleID }
}

struct AppEntry: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var path: String
    var mappings: [Mapping] = []
    /// Apps that do exactly the same as this one. Every change to the gestures applies to all of them.
    var linked: [LinkedApp] = []
    var id: String { bundleID }

    init(bundleID: String, name: String, path: String, mappings: [Mapping] = [], linked: [LinkedApp] = []) {
        self.bundleID = bundleID; self.name = name; self.path = path
        self.mappings = mappings; self.linked = linked
    }

    // Settings saved by older versions have no "linked" list
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        name = try c.decode(String.self, forKey: .name)
        path = try c.decode(String.self, forKey: .path)
        mappings = try c.decodeIfPresent([Mapping].self, forKey: .mappings) ?? []
        linked = try c.decodeIfPresent([LinkedApp].self, forKey: .linked) ?? []
    }

    /// True if the app is this entry itself or one of its linked apps
    func covers(_ id: String) -> Bool { bundleID == id || linked.contains { $0.bundleID == id } }
}

// MARK: Gestures: restoring an id, icons and groups

extension Gesture {
    init?(id: String) {
        let p = id.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 3, let f = Int(p[1]) else { return nil }
        self.init(kind: p[0], fingers: f, direction: p[2])
    }

    var symbol: String {
        switch kind {
        case "swipe": return "hand.draw"
        case "pinch": return "arrow.up.left.and.arrow.down.right"
        case "rotate": return "arrow.clockwise"
        case "tap": return "hand.tap"
        case "hold": return "timer"
        case "edge": return "arrow.right.to.line"
        case "corner": return "rectangle.inset.topright.filled"
        default: return "hand.point.up.left"
        }
    }
}

struct GestureKindInfo: Identifiable {
    let id: String
    let title: String
}

enum GestureKinds {
    static let all: [GestureKindInfo] = [
        GestureKindInfo(id: "swipe", title: L("Swipes", "החלקות")),
        GestureKindInfo(id: "pinch", title: L("Pinches", "צביטות")),
        GestureKindInfo(id: "rotate", title: L("Rotations", "סיבובים")),
        GestureKindInfo(id: "tap", title: L("Taps", "הקשות")),
        GestureKindInfo(id: "hold", title: L("Holds", "החזקות")),
        GestureKindInfo(id: "edge", title: L("Edge swipes", "החלקה מהקצה")),
        GestureKindInfo(id: "corner", title: L("Corner taps", "הקשה בפינה")),
    ]

    static func gestures(of kind: String) -> [Gesture] {
        GestureCatalog.all.filter { $0.gesture.kind == kind }.map { $0.gesture }
    }
}

// MARK: System actions (fixed macOS keyboard shortcuts)

enum SystemActions {
    private static let cmd = CGEventFlags.maskCommand.rawValue
    private static let shift = CGEventFlags.maskShift.rawValue
    private static let ctrl = CGEventFlags.maskControl.rawValue

    private static func key(_ title: String, _ code: UInt16, _ flags: UInt64) -> GestureAction {
        GestureAction(kind: .shortcut, title: title, keyCode: code, flags: flags)
    }

    static let all: [GestureAction] = [
        key("Mission Control", 126, ctrl),
        key(L("Show Active App Windows", "חלונות האפליקציה הפעילה"), 125, ctrl),
        key(L("Move to Left Desktop", "מעבר לשולחן עבודה משמאל"), 123, ctrl),
        key(L("Move to Right Desktop", "מעבר לשולחן עבודה מימין"), 124, ctrl),
        key("Spotlight", 49, cmd),
        key(L("Full Screenshot", "צילום מסך מלא"), 20, cmd | shift),
        key(L("Screenshot of Selection", "צילום אזור במסך"), 21, cmd | shift),
        key(L("Lock Screen", "נעילת מסך"), 12, cmd | ctrl),
        key(L("Switch Window in App", "החלפת חלון באפליקציה"), 50, cmd),
    ]
}

// MARK: Shortcut names and suggestions

struct ShortcutSuggestion: Identifiable {
    let name: String
    let keyLabel: String
    let keyCode: UInt16
    let flags: UInt64
    let detail: String
    var id: String { name }
    var action: GestureAction {
        GestureAction(kind: .shortcut, title: name, shortcutName: name, keyCode: keyCode, flags: flags)
    }
}

enum ShortcutSuggestions {
    private static let cmd = CGEventFlags.maskCommand.rawValue
    private static let shift = CGEventFlags.maskShift.rawValue
    private static let option = CGEventFlags.maskAlternate.rawValue

    static let common: [ShortcutSuggestion] = [
        .init(name: L("Save Document", "שמירת המסמך"), keyLabel: "⌘S", keyCode: 1, flags: cmd, detail: L("Saves the current file or document", "שומר את הקובץ או המסמך הפעיל")),
        .init(name: L("Undo", "ביטול הפעולה האחרונה"), keyLabel: "⌘Z", keyCode: 6, flags: cmd, detail: L("Reverts the last change", "מבטל את השינוי האחרון")),
        .init(name: L("Redo", "ביצוע מחדש"), keyLabel: "⇧⌘Z", keyCode: 6, flags: cmd | shift, detail: L("Brings back an undone action", "מחזיר פעולה שבוטלה")),
        .init(name: L("Find", "חיפוש"), keyLabel: "⌘F", keyCode: 3, flags: cmd, detail: L("Searches the document or page", "מחפש במסמך או בעמוד")),
        .init(name: L("Print", "הדפסה"), keyLabel: "⌘P", keyCode: 35, flags: cmd, detail: L("Opens the print dialog", "פותח את חלון ההדפסה")),
        .init(name: L("Minimize Window", "מזעור החלון"), keyLabel: "⌘M", keyCode: 46, flags: cmd, detail: L("Minimizes the active window", "ממזער את החלון הפעיל")),
        .init(name: L("Show Desktop", "הצגת שולחן העבודה"), keyLabel: "F11", keyCode: 103, flags: 0, detail: L("Temporarily hides the windows", "מסתיר זמנית את החלונות")),
        .init(name: L("Paste Without Formatting", "הדבקה ללא עיצוב"), keyLabel: "⌥⇧⌘V", keyCode: 9, flags: cmd | shift | option, detail: L("Pastes text without its original formatting", "מדביק טקסט בלי העיצוב המקורי")),
    ]

    static func appSpecific(bundleID: String) -> [ShortcutSuggestion] {
        let browser = ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac"]
        guard browser.contains(bundleID) else { return [] }
        return [
            .init(name: L("Reopen Last Closed Tab", "פתיחה מחדש של הכרטיסייה האחרונה"), keyLabel: "⇧⌘T", keyCode: 17, flags: cmd | shift, detail: L("Restores a tab that was closed", "משחזר כרטיסייה שנסגרה")),
            .init(name: L("Downloads", "הורדות"), keyLabel: "⌥⌘L", keyCode: 37, flags: cmd | option, detail: L("Opens the downloads list", "פותח את רשימת ההורדות")),
        ]
    }
}

// MARK: Keyboard shortcut display

enum ShortcutFormat {
    static func symbols(flags: UInt64) -> String {
        var s = ""
        if flags & CGEventFlags.maskControl.rawValue != 0 { s += "⌃" }
        if flags & CGEventFlags.maskAlternate.rawValue != 0 { s += "⌥" }
        if flags & CGEventFlags.maskShift.rawValue != 0 { s += "⇧" }
        if flags & CGEventFlags.maskCommand.rawValue != 0 { s += "⌘" }
        return s
    }

    static func keyName(_ e: NSEvent) -> String {
        let special: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        if let s = special[e.keyCode] { return s }
        return (e.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

// MARK: Storing apps and their gestures

@MainActor
@Observable
final class AppStore {
    var apps: [AppEntry] = []
    @ObservationIgnored private var fileURL: URL

    init() {
        let base = AppPaths.support
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("apps.json")
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([AppEntry].self, from: data) {
            apps = list
        }
    }

    func app(_ bundleID: String) -> AppEntry? { apps.first { $0.bundleID == bundleID } }

    /// The entry whose gestures apply to this app: its own entry, or the one it is linked to
    func owner(of bundleID: String) -> AppEntry? {
        app(bundleID) ?? apps.first { $0.linked.contains { $0.bundleID == bundleID } }
    }

    /// True if the app already has gestures, on its own or through a linked group
    func isListed(_ bundleID: String) -> Bool { owner(of: bundleID) != nil }

    func action(bundleID: String, gestureID: String) -> GestureAction? {
        owner(of: bundleID)?.mappings.first { $0.gestureID == gestureID }?.action
    }

    /// Adds an app by its file location. Returns the app's identifier.
    @discardableResult
    func add(url: URL) -> String? {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        // An app that is linked to a group opens its group
        if let owner = owner(of: id), owner.bundleID != id { return owner.bundleID }
        if app(id) == nil {
            var name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            apps.append(AppEntry(bundleID: id, name: name, path: url.path))
            save()
        }
        return id
    }

    /// Links another app to an entry, so it does exactly the same gestures.
    /// If that app had gestures of its own, they are replaced by the group's.
    @discardableResult
    func link(url: URL, to ownerID: String) -> Bool {
        guard let id = Bundle(url: url)?.bundleIdentifier, id != globalAppID,
              let i = apps.firstIndex(where: { $0.bundleID == ownerID }), !apps[i].covers(id) else { return false }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        // Leave any other group it was in, and drop its separate entry
        for j in apps.indices { apps[j].linked.removeAll { $0.bundleID == id } }
        apps.removeAll { $0.bundleID == id }
        guard let k = apps.firstIndex(where: { $0.bundleID == ownerID }) else { return false }
        apps[k].linked.append(LinkedApp(bundleID: id, name: name, path: url.path))
        save()
        return true
    }

    /// Takes an app out of a group. It keeps working with the global gestures only.
    func unlink(_ id: String, from ownerID: String) {
        guard let i = apps.firstIndex(where: { $0.bundleID == ownerID }) else { return }
        apps[i].linked.removeAll { $0.bundleID == id }
        save()
    }

    func removeApp(_ bundleID: String) {
        apps.removeAll { $0.bundleID == bundleID }
        save()
    }

    func setMapping(_ bundleID: String, gestureID: String, action: GestureAction) {
        guard let i = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        if let j = apps[i].mappings.firstIndex(where: { $0.gestureID == gestureID }) {
            apps[i].mappings[j].action = action
        } else {
            apps[i].mappings.append(Mapping(gestureID: gestureID, action: action))
        }
        save()
    }

    /// Updates an app's name without touching its gestures.
    func renameApp(_ bundleID: String, name: String) {
        guard let i = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        apps[i].name = name
        save()
    }

    /// Editing an existing gesture: replaces the gesture and the action, and keeps the other settings.
    func updateMapping(_ bundleID: String, id: UUID, gestureID: String, action: GestureAction) {
        guard let i = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        // If the new gesture is already defined elsewhere, the old one is removed
        apps[i].mappings.removeAll { $0.gestureID == gestureID && $0.id != id }
        if let j = apps[i].mappings.firstIndex(where: { $0.id == id }) {
            apps[i].mappings[j].gestureID = gestureID
            apps[i].mappings[j].action = action
        } else {
            apps[i].mappings.append(Mapping(gestureID: gestureID, action: action))
        }
        save()
    }

    func removeMapping(_ bundleID: String, _ id: UUID) {
        guard let i = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        apps[i].mappings.removeAll { $0.id == id }
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(apps) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
