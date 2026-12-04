import AppKit

/// A basic action that is always offered (a standard macOS keyboard shortcut).
struct BasicAction: Identifiable {
    let title: String
    let symbol: String
    let keyLabel: String
    let keyCode: UInt16
    let flags: UInt64
    var id: String { title }
    var action: GestureAction {
        GestureAction(kind: .shortcut, title: title, keyCode: keyCode, flags: flags)
    }
}

enum BasicActions {
    private static let cmd = CGEventFlags.maskCommand.rawValue
    private static let ctrl = CGEventFlags.maskControl.rawValue
    private static let shift = CGEventFlags.maskShift.rawValue
    /// In right-to-left languages (e.g. Hebrew), Safari arranges its tabs right to left
    private static let rtl = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en").characterDirection == .rightToLeft

    static let all: [BasicAction] = [
        BasicAction(title: L("Back", "חזרה אחורה"), symbol: "chevron.backward", keyLabel: "⌘[", keyCode: 33, flags: cmd),
        BasicAction(title: L("Forward", "קדימה"), symbol: "chevron.forward", keyLabel: "⌘]", keyCode: 30, flags: cmd),
        BasicAction(title: L("Close Window", "סגירת חלון"), symbol: "xmark.circle", keyLabel: "⌘W", keyCode: 13, flags: cmd),
        BasicAction(title: L("New Window", "חלון חדש"), symbol: "plus.rectangle", keyLabel: "⌘N", keyCode: 45, flags: cmd),
        BasicAction(title: L("New Tab", "כרטיסייה חדשה"), symbol: "plus.square.on.square", keyLabel: "⌘T", keyCode: 17, flags: cmd),
        BasicAction(title: L("Tab to the Left", "כרטיסייה משמאל"), symbol: "arrow.left.to.line", keyLabel: rtl ? "⇧⌘]" : "⇧⌘[", keyCode: rtl ? 30 : 33, flags: cmd | shift),
        BasicAction(title: L("Tab to the Right", "כרטיסייה מימין"), symbol: "arrow.right.to.line", keyLabel: rtl ? "⇧⌘[" : "⇧⌘]", keyCode: rtl ? 33 : 30, flags: cmd | shift),
        BasicAction(title: L("Reload", "רענון"), symbol: "arrow.clockwise", keyLabel: "⌘R", keyCode: 15, flags: cmd),
        BasicAction(title: L("Copy", "העתק"), symbol: "doc.on.doc", keyLabel: "⌘C", keyCode: 8, flags: cmd),
        BasicAction(title: L("Paste", "הדבק"), symbol: "doc.on.clipboard", keyLabel: "⌘V", keyCode: 9, flags: cmd),
    ]
}
