import Foundation

/// A slide along the trackpad edge. A continuous gesture: each step along the edge triggers the action again.
enum SlideGestures {
    static let directions = ["rup", "rdown", "lup", "ldown", "tleft", "tright", "bleft", "bright"]

    static let all: [Gesture] = directions.map { Gesture(kind: "slide", fingers: 1, direction: $0) }

    static func title(_ d: String) -> String {
        switch d {
        case "rup": return L("Slide along the right edge, up", "החלקה לאורך הקצה הימני, למעלה")
        case "rdown": return L("Slide along the right edge, down", "החלקה לאורך הקצה הימני, למטה")
        case "lup": return L("Slide along the left edge, up", "החלקה לאורך הקצה השמאלי, למעלה")
        case "ldown": return L("Slide along the left edge, down", "החלקה לאורך הקצה השמאלי, למטה")
        case "tleft": return L("Slide along the top edge, left", "החלקה לאורך הקצה העליון, שמאלה")
        case "tright": return L("Slide along the top edge, right", "החלקה לאורך הקצה העליון, ימינה")
        case "bleft": return L("Slide along the bottom edge, left", "החלקה לאורך הקצה התחתון, שמאלה")
        case "bright": return L("Slide along the bottom edge, right", "החלקה לאורך הקצה התחתון, ימינה")
        default: return d
        }
    }
}

/// Names of custom gestures, accessible from any thread
final class CustomNames: @unchecked Sendable {
    static let shared = CustomNames()
    private let lock = NSLock()
    private var names: [String: String] = [:]

    func update(_ list: [CustomGesture]) {
        lock.lock()
        names = list.reduce(into: [String: String]()) { $0[$1.id] = $1.name }
        lock.unlock()
    }

    func name(for id: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        return names[id] ?? L("Deleted gesture", "מחווה שנמחקה")
    }
}

extension Gesture {
    /// Display name (including custom gestures and edge slides)
    var displayTitle: String {
        switch kind {
        case "custom": return CustomNames.shared.name(for: direction)
        case "slide": return SlideGestures.title(direction)
        default: return title
        }
    }

    var displaySymbol: String {
        switch kind {
        case "custom": return "scribble"
        case "slide": return "arrow.up.and.down"
        default: return symbol
        }
    }
}
