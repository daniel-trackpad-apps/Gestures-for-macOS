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
    /// The action type as written in the file, when this version does not know it (saved by a newer version).
    /// Such an action is never performed, and is saved back unchanged so the newer version still has it.
    var unknownKind: String? = nil

    /// False for an action type this version does not know (including a system key it does not know).
    /// Such an action must not be performed.
    var isRunnable: Bool {
        guard unknownKind == nil else { return false }
        if kind == .shortcut, menuPath.first == "media" { return mediaKey != nil }
        return true
    }

    /// The only modifier keys an action may hold: Command, Shift, Option, Control
    static let modifierMask: UInt64 = CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue
        | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskControl.rawValue
    static let maxKeyCode: UInt16 = 127
    static let menuDepth = 1...8

    /// Why the action is not valid, or nil if it is fine. Checked when the settings are loaded.
    var validationProblem: String? {
        guard unknownKind == nil else { return nil }
        if menuPath.count > Self.menuDepth.upperBound { return "menu path too long (\(menuPath.count))" }
        switch kind {
        case .menu:
            if !Self.menuDepth.contains(menuPath.count) { return "menu path must have 1 to \(Self.menuDepth.upperBound) items" }
        case .shortcut:
            if keyCode > Self.maxKeyCode { return "key code out of range (\(keyCode))" }
            if flags & ~Self.modifierMask != 0 { return "unsupported modifier flags (\(flags))" }
        }
        return nil
    }
}

// Decoding and encoding are written by hand, so that:
// - a missing field (settings from an older or newer version) gets its default instead of failing the file,
// - an unknown action type is kept but never performed,
// - the keys written are exactly the same as in versions 2.0 to 2.4.1.
extension GestureAction {
    private enum CodingKeys: String, CodingKey { case kind, title, shortcutName, keyCode, flags, menuPath }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decode(String.self, forKey: .kind)
        if let k = Kind(rawValue: raw) {
            kind = k
            unknownKind = nil
        } else {
            kind = .shortcut
            unknownKind = raw
        }
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        shortcutName = try c.decodeIfPresent(String.self, forKey: .shortcutName)
        keyCode = try c.decodeIfPresent(UInt16.self, forKey: .keyCode) ?? 0
        flags = try c.decodeIfPresent(UInt64.self, forKey: .flags) ?? 0
        menuPath = try c.decodeIfPresent([String].self, forKey: .menuPath) ?? []
        if let problem = validationProblem {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: problem))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(unknownKind ?? kind.rawValue, forKey: .kind)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(shortcutName, forKey: .shortcutName)
        try c.encode(keyCode, forKey: .keyCode)
        try c.encode(flags, forKey: .flags)
        try c.encode(menuPath, forKey: .menuPath)
    }
}

struct Mapping: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var gestureID: String
    var action: GestureAction
}

extension Mapping {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A missing or damaged id is not a reason to lose the gesture
        id = ((try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID()
        gestureID = try c.decode(String.self, forKey: .gestureID)
        action = try c.decode(GestureAction.self, forKey: .action)
        if gestureID.isEmpty || gestureID.count > 200 {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "invalid gesture id"))
        }
    }
}

/// Another app that shares all the gestures of an AppEntry (e.g. Chrome linked to Safari).
struct LinkedApp: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var path: String
    var id: String { bundleID }
}

extension LinkedApp {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        guard !bundleID.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "empty app id"))
        }
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? bundleID
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
    }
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

    // Settings saved by older versions have no "linked" list.
    // Gestures and linked apps are read one by one: one that cannot be read is skipped, the rest are kept.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        guard !bundleID.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "empty app id"))
        }
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? bundleID
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        mappings = try c.decodeLossyList(Mapping.self, forKey: .mappings, userInfo: decoder.userInfo,
                                         what: "\(bundleID) gesture") ?? []
        linked = try c.decodeLossyList(LinkedApp.self, forKey: .linked, userInfo: decoder.userInfo,
                                       what: "\(bundleID) linked app") ?? []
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

/// What linking an app to a group does to other apps, for the confirmation dialog
struct LinkImpact: Equatable, Sendable {
    /// The main app of the group the app leaves, if it is now linked to another group
    var leavesGroupOf: String?
    /// Apps linked to it, which join the new group together with it
    var movingApps: [String]
    /// True if the app has gestures of its own, which are replaced by the group's
    var replacesOwnGestures: Bool
}

@MainActor
@Observable
final class AppStore {
    var apps: [AppEntry] = []
    /// Set when apps.json could not be read in full. The window shows a short message about it.
    private(set) var loadIssue: SettingsLoadIssue?
    @ObservationIgnored private var fileURL: URL

    /// `folder` is replaced only in tests
    init(folder: URL = AppPaths.support) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("apps.json")
        let result = SettingsFile.loadList(AppEntry.self, from: fileURL)
        if let list = result.value {
            apps = list
        }
        loadIssue = result.issue
        // Skipped items now live only in the backup copy. Save once without them,
        // so a new backup is not made again on every launch.
        if case .skippedItems = result.issue?.kind, result.issue?.backup != nil { save() }
    }

    /// The user closed the message about the settings file
    func dismissLoadIssue() { loadIssue = nil }

    /// True if changes are not saved in this run, because the original file could not be read or kept aside
    var isReadOnly: Bool { SettingsFile.isReadOnly(fileURL) }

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
        guard let id = Bundle(url: url)?.bundleIdentifier else { return false }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return link(bundleID: id, name: name, path: url.path, to: ownerID)
    }

    /// Links an app (by its identifier) to an entry. See link(url:to:).
    /// If the app leads a group of its own, the apps linked to it join the new group together with it,
    /// so none of them is left without gestures.
    @discardableResult
    func link(bundleID id: String, name: String, path: String, to ownerID: String) -> Bool {
        guard id != globalAppID,
              let i = apps.firstIndex(where: { $0.bundleID == ownerID }), !apps[i].covers(id) else { return false }
        // Apps that were linked to it come along
        let followers = (app(id)?.linked ?? []).filter { $0.bundleID != ownerID && $0.bundleID != id }
        // Leave any other group it was in, and drop its separate entry
        for j in apps.indices { apps[j].linked.removeAll { $0.bundleID == id } }
        apps.removeAll { $0.bundleID == id }
        guard let k = apps.firstIndex(where: { $0.bundleID == ownerID }) else { return false }
        apps[k].linked.append(LinkedApp(bundleID: id, name: name, path: path))
        for f in followers where !apps[k].covers(f.bundleID) {
            apps[k].linked.append(f)
        }
        save()
        return true
    }

    /// Takes an app out of a group. It keeps working with the global gestures only.
    func unlink(_ id: String, from ownerID: String) {
        guard let i = apps.firstIndex(where: { $0.bundleID == ownerID }) else { return }
        apps[i].linked.removeAll { $0.bundleID == id }
        save()
    }

    /// Removes an app and its gestures.
    /// If other apps are linked to it, they keep the gestures: the first of them becomes the main entry of the group.
    func removeApp(_ bundleID: String) {
        guard let i = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        let entry = apps[i]
        if bundleID != globalAppID, let next = entry.linked.first {
            apps[i] = AppEntry(bundleID: next.bundleID, name: next.name, path: next.path,
                               mappings: entry.mappings, linked: Array(entry.linked.dropFirst()))
        } else {
            apps.remove(at: i)
        }
        // Any other entry with the same identifier (should not exist) is removed too, as before
        apps.removeAll { $0.bundleID == bundleID }
        save()
    }

    // MARK: Who else is affected (for the confirmation dialogs)

    /// Names of the apps linked to this entry. When it is removed they keep the gestures,
    /// and the first of them becomes the main app of the group.
    func linkedAppNames(of bundleID: String) -> [String] {
        app(bundleID)?.linked.map(\.name) ?? []
    }

    /// What happens to other apps when `bundleID` is linked to the group of `ownerID`:
    /// the group it leaves (if it is a member of another group), and the apps that move with it
    /// (if it leads a group of its own). It also tells whether its own gestures are replaced.
    func linkImpact(of bundleID: String, to ownerID: String) -> LinkImpact {
        let own = app(bundleID)
        let previousOwner = own == nil ? owner(of: bundleID) : nil
        let followers = (own?.linked ?? []).filter { $0.bundleID != ownerID && $0.bundleID != bundleID }
        return LinkImpact(leavesGroupOf: previousOwner.flatMap { $0.bundleID == ownerID ? nil : $0.displayName },
                          movingApps: followers.map(\.name),
                          replacesOwnGestures: !(own?.mappings.isEmpty ?? true))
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
        SettingsFile.save(apps, to: fileURL)
    }
}
