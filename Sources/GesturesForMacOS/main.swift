import AppKit
import Darwin
import Sparkle

/// `--smoke-test`, used by release.sh on the built app: checks that the trackpad reader and Sparkle load,
/// prints one line and exits. No window, no listening, no settings read or written.
enum SmokeTest {
    static func run() -> Int32 {
        // The same framework and symbols MultitouchMonitor.start uses
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        let symbols = ["MTDeviceCreateList", "MTRegisterContactFrameCallback", "MTUnregisterContactFrameCallback",
                       "MTDeviceStart", "MTDeviceStop"]
        var multitouch = false
        if let h = dlopen(path, RTLD_NOW) {
            multitouch = symbols.allSatisfy { dlsym(h, $0) != nil }
        }
        // Sparkle.framework is linked, so this also confirms it is in the bundle and loads
        let sparkle = NSClassFromString("SPUStandardUpdaterController") is SPUStandardUpdaterController.Type

        let ok = multitouch && sparkle
        let line = "SMOKE \(ok ? "OK" : "FAIL") version=\(SystemInfo.version) build=\(SystemInfo.build) "
            + "multitouch=\(multitouch ? "ok" : "missing") sparkle=\(sparkle ? "ok" : "missing")"
        print(line)
        fflush(stdout)
        return ok ? 0 : 1
    }
}

if CommandLine.arguments.contains("--smoke-test") {
    exit(SmokeTest.run())
}

// Only one copy runs at a time: two copies would each run every gesture. If another copy is already
// running (and this is not the new copy started by "Restart App"), ask it to show its window and quit.
if !CommandLine.arguments.contains(AppDelegate.relaunchArgument), let id = Bundle.main.bundleIdentifier {
    let me = ProcessInfo.processInfo.processIdentifier
    // A copy that is just quitting (e.g. replaced by a new build) gets up to a second to finish
    func stillRunning(_ app: NSRunningApplication) -> Bool {
        for _ in 0..<10 {
            if kill(app.processIdentifier, 0) != 0 { return false }   // signal 0 only checks that the process exists
            usleep(100_000)
        }
        return true
    }
    if let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .first(where: { other in
            // If two copies start at the same moment, the older one stays (then the lower process id)
            let mine = NSRunningApplication.current.launchDate ?? .distantFuture
            let theirs = other.launchDate ?? .distantPast
            let olderThanMe = theirs < mine || (theirs == mine && other.processIdentifier < me)
            return other.processIdentifier != me && !other.isTerminated && olderThanMe && stillRunning(other)
        }) {
        DistributedNotificationCenter.default().postNotificationName(
            AppDelegate.showWindowNotification, object: nil, userInfo: nil, deliverImmediately: true)
        other.activate()
        exit(0)
    }
}

AppPaths.migrateLegacyIfNeeded()

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
