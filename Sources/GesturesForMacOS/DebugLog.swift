import Foundation

/// Diagnostic log: ~/Library/Application Support/GesturesForMacOS/debug.log
/// Written only when something happens (launch, a gesture, sleep and wake), so it stays light.
/// When it grows past the limit, the older half is dropped and the recent half is kept.
/// Safe to call from any thread (the trackpad thread writes to it too).
enum DebugLog {
    static let maxSize: UInt64 = 200_000

    static var url: URL {
        AppPaths.support.appendingPathComponent("debug.log")
    }

    private static let lock = NSLock()
    /// Local time with milliseconds, e.g. 2026-12-11T14:05:03.412+02:00. Used only under the lock.
    nonisolated(unsafe) private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    /// The launch line, written again at the top after the log is trimmed. Used only under the lock.
    nonisolated(unsafe) private static var header: String?

    static func write(_ line: String) {
        lock.withLock { append(line) }
    }

    /// Writes the launch line and remembers it, so it stays at the top even after trimming
    static func writeHeader(_ line: String) {
        lock.withLock {
            header = line
            append(line)
        }
    }

    /// Makes sure the log file exists (with the launch line if it was just created) and returns its location
    @discardableResult
    static func ensureExists() -> URL {
        lock.withLock {
            let u = url
            if !FileManager.default.fileExists(atPath: u.path) {
                append(header ?? "Diagnostic log created")
            }
            return u
        }
    }

    /// The last `count` lines of the log, or an empty string if there is none
    static func lastLines(_ count: Int) -> String {
        lock.withLock {
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return "" }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            return lines.suffix(count).joined(separator: "\n")
        }
    }

    // MARK: Under the lock

    private static func append(_ line: String) {
        let stamp = formatter.string(from: Date())
        guard let data = "\(stamp) \(line)\n".data(using: .utf8) else { return }
        let u = url
        // Opened for reading and writing: trimming reads the recent half back before rewriting the file
        if let h = try? FileHandle(forUpdating: u) {
            defer { try? h.close() }
            if let size = try? h.seekToEnd(), size > maxSize { keepRecentHalf(h, size: size, stamp: stamp) }
            try? h.write(contentsOf: data)
        } else {
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: u)
        }
    }

    /// Keeps the recent half of the log (from a line start), with the launch line on top. Leaves the handle at the end.
    private static func keepRecentHalf(_ h: FileHandle, size: UInt64, stamp: String) {
        let keepFrom = size - maxSize / 2
        var kept = Data()
        if (try? h.seek(toOffset: keepFrom)) != nil, let tail = try? h.readToEnd() {
            if let newline = tail.firstIndex(of: UInt8(ascii: "\n")) {
                kept = tail[tail.index(after: newline)...]
            }
        }
        var top = "\(stamp) (older lines removed)\n"
        if let header { top = "\(stamp) \(header)\n" + top }
        try? h.truncate(atOffset: 0)
        try? h.write(contentsOf: Data(top.utf8) + kept)
    }
}

/// Facts about this copy of the app and this Mac, for the diagnostic log and feedback reports.
/// Contains nothing personal: no user name, no paths, no settings.
enum SystemInfo {
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }

    /// e.g. "15.2 (24C101)"
    static var macOS: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var s = "\(v.majorVersion).\(v.minorVersion)"
        if v.patchVersion > 0 { s += ".\(v.patchVersion)" }
        let full = ProcessInfo.processInfo.operatingSystemVersionString
        if let open = full.range(of: "(Build "), let close = full.range(of: ")", range: open.upperBound..<full.endIndex) {
            s += " (\(full[open.upperBound..<close.lowerBound]))"
        }
        return s
    }

    /// The architecture this copy runs as: arm64 or x86_64
    static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    /// True when an Intel build runs on Apple Silicon through Rosetta
    static var isTranslated: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &value, &size, nil, 0) == 0 && value == 1
    }

    /// e.g. "arm64" or "x86_64 (Rosetta)"
    static var processor: String { architecture + (isTranslated ? " (Rosetta)" : "") }
}
