import Foundation

/// Description of a gesture. A simple structure so it is easy to store as JSON later.
struct Gesture: Hashable, Sendable {
    let kind: String       // swipe / pinch / rotate / tap / hold / edge / corner
    let fingers: Int
    let direction: String

    var id: String { "\(kind)-\(fingers)-\(direction)" }

    private var n: String {
        switch fingers {
        case 1: return L("with 1 finger", "באצבע אחת")
        case 2: return L("with 2 fingers", "בשתי אצבעות")
        case 3: return L("with 3 fingers", "בשלוש אצבעות")
        default: return L("with 4 fingers", "בארבע אצבעות")
        }
    }

    var title: String {
        let dirs = ["left": L("left", "שמאלה"), "right": L("right", "ימינה"), "up": L("up", "למעלה"), "down": L("down", "למטה")]
        let edges = ["left": L("left", "השמאלי"), "right": L("right", "הימני"), "top": L("top", "העליון"), "bottom": L("bottom", "התחתון")]
        let corners = ["tl": L("top-left", "שמאלית עליונה"), "tr": L("top-right", "ימנית עליונה"), "bl": L("bottom-left", "שמאלית תחתונה"), "br": L("bottom-right", "ימנית תחתונה")]
        switch kind {
        case "swipe":  return L("Swipe \(dirs[direction] ?? direction) \(n)", "החלקה \(dirs[direction] ?? direction) \(n)")
        case "pinch":  return (direction == "in" ? L("Pinch in", "צביטה פנימה") : L("Pinch out", "צביטה החוצה")) + (fingers > 2 ? " \(n)" : "")
        case "rotate": return (direction == "cw" ? L("Rotate clockwise", "סיבוב עם כיוון השעון") : L("Rotate counterclockwise", "סיבוב נגד כיוון השעון")) + (fingers > 2 ? " \(n)" : "")
        case "tap":    return L("Tap \(n)", "הקשה \(n)")
        case "hold":   return L("Hold \(n)", "החזקה \(n)")
        case "edge":   return L("Swipe from the \(edges[direction] ?? direction) edge", "החלקה מהקצה \(edges[direction] ?? direction)")
        case "corner": return L("Tap the \(corners[direction] ?? direction) corner", "הקשה בפינה \(corners[direction] ?? direction)")
        default:       return "\(kind) \(direction)"
        }
    }
}

enum GestureCatalog {
    struct Info {
        let gesture: Gesture
        let defaultOn: Bool
    }

    /// All gestures the app knows. defaultOn = enabled by default (does not clash with the system).
    static let all: [Info] = {
        var l: [Info] = []
        func add(_ k: String, _ f: Int, _ d: String, _ on: Bool = false) {
            l.append(Info(gesture: Gesture(kind: k, fingers: f, direction: d), defaultOn: on))
        }
        for d in ["left", "right"] { add("swipe", 2, d, true) }
        for f in [3, 4] { for d in ["left", "right", "up", "down"] { add("swipe", f, d) } }
        for f in [2, 3, 4] { for d in ["in", "out"] { add("pinch", f, d, f == 3) } }
        for f in [2, 3] { for d in ["cw", "ccw"] { add("rotate", f, d, f == 3) } }
        for f in [2, 3, 4] { add("tap", f, "", f == 4) }
        add("hold", 3, "", true)
        for d in ["left", "right", "top", "bottom"] { add("edge", 1, d) }
        for d in ["tl", "tr", "bl", "br"] { add("corner", 1, d) }
        return l
    }()
}

/// Which gestures are enabled. Stored in UserDefaults.
@MainActor
enum GestureSettings {
    private static let key = "enabledGestures"

    static var enabled: Set<String> = {
        if let a = UserDefaults.standard.array(forKey: key) as? [String] { return Set(a) }
        return defaults()
    }()

    private static func defaults() -> Set<String> {
        Set(GestureCatalog.all.filter { $0.defaultOn }.map { $0.gesture.id })
    }

    static func isEnabled(_ g: Gesture) -> Bool { enabled.contains(g.id) }

    static func toggle(_ id: String) {
        if enabled.contains(id) { enabled.remove(id) } else { enabled.insert(id) }
        UserDefaults.standard.set(Array(enabled), forKey: key)
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
        enabled = defaults()
    }
}
