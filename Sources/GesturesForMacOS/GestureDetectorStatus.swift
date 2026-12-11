/// Whether reading the trackpad directly (three/four-finger gestures, taps, corners, edges, custom gestures) works
enum TrackpadStatus: Equatable, Sendable {
    /// Connected to this many multitouch devices
    case ok(devices: Int)
    /// The reader works, but no trackpad is connected. Connects automatically when one is.
    case noDevices
    /// The system's private multitouch framework could not be loaded
    case frameworkUnavailable
    /// Not started yet, or stopped (paused, asleep)
    case notStarted

    var isOK: Bool {
        if case .ok = self { return true }
        return false
    }
}

extension GestureDetector {
    /// Whether listening to system events is actually working (the event tap: two-finger gestures)
    var isListening: Bool { tap != nil }

    /// Both the event tap and the trackpad reading work
    var isFullyListening: Bool { isListening && trackpadStatus.isOK }
}
