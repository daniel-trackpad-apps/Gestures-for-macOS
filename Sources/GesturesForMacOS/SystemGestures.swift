import Foundation

/// Checks whether a gesture clashes with gestures set in the macOS trackpad settings.
/// If a setting is not found, no conflict is reported.
enum SystemGestures {
    private static let domains = [
        "com.apple.AppleMultitouchTrackpad",
        "com.apple.driver.AppleBluetoothMultitouch.trackpad",
    ]

    private static func values(_ key: String) -> [Int] {
        domains.compactMap { domain in
            guard let v = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else { return nil }
            return (v as? NSNumber)?.intValue
        }
    }

    private static func isOn(_ key: String) -> Bool { values(key).contains { $0 != 0 } }
    private static func has(_ key: String, _ value: Int) -> Bool { values(key).contains(value) }

    /// "Swipe between pages" with two fingers (default: on)
    private static var swipeBetweenPagesTwoFingers: Bool {
        guard let n = UserDefaults.standard.object(forKey: "AppleEnableSwipeNavigateWithScrolls") as? NSNumber else {
            return true
        }
        return n.boolValue
    }

    /// A short description of what the system does with the gesture, or nil if there is no conflict.
    static func conflict(for g: Gesture) -> String? {
        switch g.kind {
        case "swipe":
            let horizontal = g.direction == "left" || g.direction == "right"
            switch g.fingers {
            case 2:
                if horizontal && swipeBetweenPagesTwoFingers {
                    return L("Swipe between pages (Back and Forward in Safari, Finder and other apps)", "החלקה בין דפים (חזרה וקדימה בספארי, בפיינדר ובעוד אפליקציות)")
                }
                return nil
            case 3:
                if isOn("TrackpadThreeFingerDrag") { return L("Three-finger drag", "גרירה בשלוש אצבעות") }
                if horizontal {
                    if has("TrackpadThreeFingerHorizSwipeGesture", 2) { return L("Switch between full-screen apps (three fingers)", "מעבר בין אפליקציות במסך מלא (בשלוש אצבעות)") }
                    if has("TrackpadThreeFingerHorizSwipeGesture", 1) { return L("Swipe between pages (three fingers)", "החלקה בין דפים (בשלוש אצבעות)") }
                } else if isOn("TrackpadThreeFingerVertSwipeGesture") {
                    return L("Mission Control and App Exposé (three fingers)", "Mission Control ו־App Exposé (בשלוש אצבעות)")
                }
                return nil
            case 4:
                if horizontal {
                    return isOn("TrackpadFourFingerHorizSwipeGesture") ? L("Switch between full-screen apps (four fingers)", "מעבר בין אפליקציות במסך מלא (בארבע אצבעות)") : nil
                }
                return isOn("TrackpadFourFingerVertSwipeGesture") ? L("Mission Control and App Exposé (four fingers)", "Mission Control ו־App Exposé (בארבע אצבעות)") : nil
            default:
                return nil
            }
        case "pinch":
            if g.fingers == 2 { return isOn("TrackpadPinch") ? L("Zoom in and out (two fingers)", "הגדלה והקטנה (Zoom) בשתי אצבעות") : nil }
            if g.fingers == 4 {
                if g.direction == "in" {
                    return isOn("TrackpadFourFingerPinchGesture") ? L("Launchpad (four-finger pinch)", "Launchpad (צביטה בארבע אצבעות)") : nil
                }
                return isOn("TrackpadFiveFingerPinchGesture") ? L("Show Desktop (four-finger spread)", "הצגת שולחן העבודה (פיסוק בארבע אצבעות)") : nil
            }
            return nil
        case "rotate":
            if g.fingers == 2 { return isOn("TrackpadRotate") ? L("Rotate (two fingers)", "סיבוב בשתי אצבעות") : nil }
            return nil
        case "tap":
            if g.fingers == 3 {
                return isOn("TrackpadThreeFingerTapGesture") ? L("Look Up (three-finger tap)", "חיפוש ופרטים (Look up) בהקשה בשלוש אצבעות") : nil
            }
            if g.fingers == 2 {
                return (isOn("Clicking") && isOn("TrackpadRightClick")) ? L("Secondary click (two-finger tap)", "קליק ימני (הקשה בשתי אצבעות)") : nil
            }
            return nil
        case "hold":
            if g.fingers == 3 { return isOn("TrackpadThreeFingerDrag") ? L("Three-finger drag", "גרירה בשלוש אצבעות") : nil }
            return nil
        case "corner":
            let v = values("TrackpadCornerSecondaryClick")
            if g.direction == "br", v.contains(2) { return L("Secondary click in the bottom-right corner", "קליק ימני בפינה הימנית התחתונה") }
            if g.direction == "bl", v.contains(1) { return L("Secondary click in the bottom-left corner", "קליק ימני בפינה השמאלית התחתונה") }
            if isOn("Clicking") { return L("Tap to click: a tap in the corner also clicks whatever is under the pointer", "הקשה ללחיצה: הקשה בפינה גם לוחצת על מה שנמצא מתחת לסמן") }
            return nil
        default:
            return nil
        }
    }
}
