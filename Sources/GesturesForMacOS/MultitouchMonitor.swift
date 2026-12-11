import AppKit
import IOKit

private typealias MTCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
private typealias MTCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
private typealias MTRegisterFn = @convention(c) (UnsafeMutableRawPointer, MTCallback) -> Void
private typealias MTStartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
private typealias MTStopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

/// One lock for everything the trackpad thread touches.
///
/// Frames arrive on an internal MultitouchSupport thread (possibly a different one per trackpad),
/// while start() and stop() run on the main thread (wake from sleep, pause, a trackpad connected).
/// Every frame runs entirely under this lock, so frames from two trackpads never interleave and the
/// main thread never resets the state in the middle of a frame.
///
/// Why this cannot deadlock:
/// - Inside the lock, frame() only computes, calls StrokeEngine.frame (which may briefly take the
///   StrokeEngine config lock), reads the MouseDownClock lock, and hands results to the main thread
///   with DispatchQueue.main.async. Neither of those locks is ever held while waiting for touchLock,
///   and nothing inside touchLock uses DispatchQueue.main.sync or waits for the main thread.
/// - The main thread takes touchLock only for short assignments, and never while calling
///   MTUnregister/MTDeviceStop, which may wait for a frame in progress.
private let touchLock = NSLock()

/// Protected by touchLock: written on the main thread in start()/stop(), read by touchCallback.
nonisolated(unsafe) private var activeMonitor: MultitouchMonitor?

private let touchCallback: MTCallback = { device, data, count, ts, _ in
    touchLock.lock()
    activeMonitor?.frame(device, data, Int(count), ts)
    touchLock.unlock()
    return 0
}

/// When a mouse button last went down (system uptime). Written on the main thread by the event tap,
/// read on the trackpad thread to tell a physical click apart from a tap.
final class MouseDownClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: TimeInterval = 0

    func mark(_ t: TimeInterval) { lock.withLock { time = t } }
    var last: TimeInterval { lock.withLock { time } }
}

/// Reads the trackpad directly to detect three/four-finger gestures, taps, holds, edges and corners.
/// Also feeds every frame to the stroke engine (edge slide and custom gestures).
///
/// Threading: the device list, the status and the reconnect logic are used on the main thread only.
/// The gesture state below (and onGesture) is protected by touchLock. Hence @unchecked Sendable.
final class MultitouchMonitor: @unchecked Sendable {
    /// Called on the main queue
    var onGesture: (@Sendable (Gesture) -> Void)? {
        get { touchLock.withLock { gestureHandler } }
        set { touchLock.withLock { gestureHandler = newValue } }
    }

    /// Physical mouse-button presses, marked by GestureDetector's event tap
    let mouseDowns = MouseDownClock()

    /// Whether reading the trackpad works. Main thread only.
    private(set) var status: TrackpadStatus = .notStarted

    private var devices: CFArray?
    private var unregisterFn: MTRegisterFn?
    private var stopFn: MTStopFn?

    private typealias Pts = [Int32: (x: Float, y: Float)]

    // MARK: Gesture state, protected by touchLock (inside frame() read directly, never via onGesture)
    private var gestureHandler: (@Sendable (Gesture) -> Void)?
    private var active = false
    private var peak = 0
    private var peakFrames = 0
    private var startTS: Double = 0
    private var lastTS: Double = 0
    private var firstX: Float = 0
    private var firstY: Float = 0
    private var startPts: Pts = [:]
    private var lastPts: Pts = [:]
    /// The trackpad the current gesture started on. With two trackpads connected (built-in and
    /// Magic Trackpad), touches from the other one are ignored until the gesture ends, so fingers never mix.
    private var gestureDevice: UnsafeMutableRawPointer?
    /// System uptime when the fingers touched down, and of the last frame that still had fingers.
    /// Compared with physical mouse-button presses (same clock, not the MultitouchSupport timestamp).
    private var startUptime: TimeInterval = 0
    private var lastUptime: TimeInterval = 0

    // MARK: Main thread only
    private var notifyPort: IONotificationPortRef?
    private var restartPending = false

    func start() {
        watchDevices()
        guard devices == nil else { return }
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let h = dlopen(path, RTLD_NOW) else {
            setStatus(.frameworkUnavailable, detail: "dlopen")
            return
        }
        func sym(_ name: String) -> UnsafeMutableRawPointer? {
            if let p = dlsym(h, name) { return p }
            setStatus(.frameworkUnavailable, detail: name)
            return nil
        }
        guard let c = sym("MTDeviceCreateList"),
              let r = sym("MTRegisterContactFrameCallback"),
              let u = sym("MTUnregisterContactFrameCallback"),
              let s = sym("MTDeviceStart"),
              let t = sym("MTDeviceStop") else { return }

        let create = unsafeBitCast(c, to: MTCreateListFn.self)
        let register = unsafeBitCast(r, to: MTRegisterFn.self)
        let startDev = unsafeBitCast(s, to: MTStartFn.self)
        unregisterFn = unsafeBitCast(u, to: MTRegisterFn.self)
        stopFn = unsafeBitCast(t, to: MTStopFn.self)

        // With no list at all, keep an empty one, so a trackpad connected later is still picked up (devicesChanged)
        let list = create()?.takeRetainedValue() ?? (NSArray() as CFArray)
        devices = list
        touchLock.withLock { activeMonitor = self }
        let count = CFArrayGetCount(list)
        for i in 0..<count {
            guard let p = CFArrayGetValueAtIndex(list, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: p)
            register(dev, touchCallback)
            startDev(dev, 0)
        }
        setStatus(count > 0 ? .ok(devices: count) : .noDevices)
    }

    func stop() {
        defer { status = .notStarted }
        guard let list = devices else { return }
        // Outside the lock: MultitouchSupport may wait for a frame in progress, and that frame holds the lock
        for i in 0..<CFArrayGetCount(list) {
            guard let p = CFArrayGetValueAtIndex(list, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: p)
            unregisterFn?(dev, touchCallback)
            stopFn?(dev)
        }
        devices = nil
        touchLock.withLock {
            activeMonitor = nil
            active = false
            gestureDevice = nil
            // A gesture cut off in the middle never gets its "no fingers" frame, so the next one starts clean
            StrokeEngine.shared.reset()
        }
    }

    /// Records the status and writes it to the diagnostic log when it changes. Main thread only.
    private func setStatus(_ s: TrackpadStatus, detail: String = "") {
        guard s != status else { return }
        status = s
        switch s {
        case .ok(let n):
            DebugLog.write(L("Trackpad reading started: \(n) device(s)", "קריאת משטח המגע התחילה: \(n) מכשירים"))
        case .noDevices:
            DebugLog.write(L("No trackpad found, waiting for one to be connected", "לא נמצא משטח מגע, ממתין לחיבור"))
        case .frameworkUnavailable:
            DebugLog.write(L("Could not load the trackpad reader (\(detail)), only two-finger gestures can work",
                             "לא ניתן לטעון את קורא משטח המגע (\(detail)), רק מחוות של שתי אצבעות יכולות לעבוד"))
        case .notStarted:
            break
        }
    }

    /// Reconnects automatically when a trackpad is connected or removed (e.g. a Magic Trackpad
    /// turned on after the app started), without needing a restart.
    private func watchDevices() {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            MultitouchMonitor.drain(iterator)
            guard let refcon else { return }
            Unmanaged<MultitouchMonitor>.fromOpaque(refcon).takeUnretainedValue().devicesChanged()
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, type, IOServiceMatching("AppleMultitouchDevice"),
                                                callback, ctx, &it) == KERN_SUCCESS {
                MultitouchMonitor.drain(it)   // skips the devices that already exist and arms the notification
            }
        }
    }

    private static func drain(_ it: io_iterator_t) {
        var s = IOIteratorNext(it)
        while s != 0 {
            IOObjectRelease(s)
            s = IOIteratorNext(it)
        }
    }

    private func devicesChanged() {
        guard devices != nil, !restartPending else { return }
        restartPending = true
        // Give the new trackpad a moment to finish connecting
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.restartPending = false
            guard self.devices != nil else { return }
            self.stop()
            self.start()
            DebugLog.write("A trackpad was connected or removed, reconnected to all trackpads")
        }
    }

    /// Runs on the MultitouchSupport thread, always under touchLock (see touchCallback)
    fileprivate func frame(_ device: UnsafeMutableRawPointer?, _ data: UnsafeMutableRawPointer?, _ count: Int, _ ts: Double) {
        if let g = gestureDevice, g != device { return }
        let now = ProcessInfo.processInfo.systemUptime
        var pts: Pts = [:]
        if let data {
            for i in 0..<count {
                let base = data + i * 96
                // state 4 = finger touching the trackpad
                guard base.load(fromByteOffset: 20, as: Int32.self) == 4 else { continue }
                let id = base.load(fromByteOffset: 24, as: Int32.self)
                let x = base.load(fromByteOffset: 32, as: Float.self)
                let y = base.load(fromByteOffset: 36, as: Float.self)
                pts[id] = (x, y)
            }
        }
        let n = pts.count
        gestureDevice = n > 0 ? device : nil

        // The stroke engine runs first, so it can mark the gesture as already handled
        StrokeEngine.shared.frame(pts.values.map { (x: $0.x, y: $0.y) }, ts)

        if n > 0 {
            if !active {
                active = true; peak = 0; peakFrames = 0; startTS = ts; startUptime = now
                firstX = pts.values.map { $0.x }.reduce(0, +) / Float(n)
                firstY = pts.values.map { $0.y }.reduce(0, +) / Float(n)
            }
            lastTS = ts
            lastUptime = now
            if n > peak { peak = n; peakFrames = 0 }
            if n == peak {
                peakFrames += 1
                if peakFrames == 1 || peakFrames == 4 { startPts = pts }
                lastPts = pts
            }
        } else if active {
            active = false
            finish()
        }
    }

    private func centroid(_ p: Pts, _ ids: [Int32]) -> (x: Float, y: Float) {
        let c = Float(ids.count)
        return (ids.map { p[$0]!.x }.reduce(0, +) / c, ids.map { p[$0]!.y }.reduce(0, +) / c)
    }

    private func finish() {
        let k = peak
        guard k >= 1, k <= 4 else { return }
        let ids = startPts.keys.filter { lastPts[$0] != nil }
        guard !ids.isEmpty else { return }

        let dur = lastTS - startTS
        let sc = centroid(startPts, ids)
        let lc = centroid(lastPts, ids)
        let dx = lc.x - sc.x
        let dy = lc.y - sc.y
        let moved = hypot(dx, dy)

        var s0: Float = 0, s1: Float = 0, rot: Float = 0
        for id in ids {
            let a = startPts[id]!, b = lastPts[id]!
            s0 += hypot(a.x - sc.x, a.y - sc.y)
            s1 += hypot(b.x - lc.x, b.y - lc.y)
            var d = atan2(b.y - lc.y, b.x - lc.x) - atan2(a.y - sc.y, a.x - sc.x)
            if d > .pi { d -= 2 * .pi }
            if d < -.pi { d += 2 * .pi }
            rot += d
        }
        s0 /= Float(ids.count); s1 /= Float(ids.count); rot /= Float(ids.count)
        let ratio = s0 > 0.01 ? s1 / s0 : 1

        var g: Gesture?
        if k >= 3 {
            if moved < 0.12, ratio < 0.75 || ratio > 1.35 {
                g = Gesture(kind: "pinch", fingers: k, direction: ratio < 1 ? "in" : "out")
            } else if moved < 0.12, abs(rot) > 0.35 {
                g = Gesture(kind: "rotate", fingers: k, direction: rot > 0 ? "ccw" : "cw")
            } else if moved >= 0.15, dur < 0.9 {
                let d = abs(dx) > abs(dy) ? (dx > 0 ? "right" : "left") : (dy > 0 ? "up" : "down")
                g = Gesture(kind: "swipe", fingers: k, direction: d)
            } else if moved < 0.04, dur < 0.25 {
                g = Gesture(kind: "tap", fingers: k, direction: "")
            } else if moved < 0.04, dur > 0.8 {
                g = Gesture(kind: "hold", fingers: k, direction: "")
            }
        } else if k == 2 {
            if moved < 0.03, dur < 0.25 { g = Gesture(kind: "tap", fingers: 2, direction: "") }
        } else {
            if moved < 0.03, dur < 0.25 {
                let xs = firstX < 0.2, xl = firstX > 0.8, yb = firstY < 0.2, yt = firstY > 0.8
                if (xs || xl) && (yb || yt) {
                    let d = (yt ? "t" : "b") + (xs ? "l" : "r")
                    g = Gesture(kind: "corner", fingers: 1, direction: d)
                }
            } else if dur < 0.6 {
                if firstX < 0.06, dx > 0.25, abs(dx) > 2 * abs(dy) { g = Gesture(kind: "edge", fingers: 1, direction: "left") }
                else if firstX > 0.94, dx < -0.25, abs(dx) > 2 * abs(dy) { g = Gesture(kind: "edge", fingers: 1, direction: "right") }
                else if firstY > 0.94, dy < -0.25, abs(dy) > 2 * abs(dx) { g = Gesture(kind: "edge", fingers: 1, direction: "top") }
                else if firstY < 0.06, dy > 0.25, abs(dy) > 2 * abs(dx) { g = Gesture(kind: "edge", fingers: 1, direction: "bottom") }
            }
        }

        // A gesture that was already handled (edge slide, custom gesture or recording) is not detected again as a regular gesture
        if let g, !StrokeEngine.shared.consumed {
            // A physical click while the fingers were on the trackpad is a click, not a tap.
            // Tap to click sends its mouse-down only after the fingers lift (after lastUptime), so it is not affected.
            if g.kind == "tap" || g.kind == "corner" {
                let down = mouseDowns.last
                if down >= startUptime && down <= lastUptime {
                    let id = g.id
                    DispatchQueue.main.async {
                        DebugLog.write(L("\(id) · ignored, a click happened during the touch",
                                         "\(id) · לא בוצעה, הייתה לחיצה בזמן המגע"))
                    }
                    return
                }
            }
            let cb = gestureHandler   // not onGesture: its getter takes touchLock, which this frame already holds
            DispatchQueue.main.async { cb?(g) }
        }
    }
}
