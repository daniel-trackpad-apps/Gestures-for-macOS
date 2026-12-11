import Foundation

/// Something that went wrong while reading a settings file, for a simple message in the window.
struct SettingsLoadIssue: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Some items could not be read and were skipped. The rest were loaded.
        case skippedItems(Int)
        /// The whole file could not be read. Nothing was loaded from it.
        case unreadable
    }

    let kind: Kind
    /// The settings file itself (apps.json or custom-gestures.json)
    let file: URL
    /// Where a copy of the original file was kept, if one was made
    let backup: URL?
    /// True if changes are not saved during this run, so the original file is not overwritten
    let readOnly: Bool

    /// A short message for the user
    var message: String {
        if readOnly {
            return L("Your saved gestures could not be read. To protect them, changes will not be saved until the app is restarted.",
                     "לא הצלחנו לקרוא את המחוות השמורות. כדי לא לפגוע בהן, שינויים לא יישמרו עד שהאפליקציה תופעל מחדש.")
        }
        switch kind {
        case .skippedItems:
            return L("Some saved gestures could not be read and were skipped. A copy of the original settings was kept.",
                     "חלק מהמחוות השמורות לא נקראו ודולגו. נשמר עותק של ההגדרות המקוריות.")
        case .unreadable:
            return L("Your saved gestures could not be read. A copy of them was kept.",
                     "לא הצלחנו לקרוא את המחוות השמורות. נשמר מהן עותק.")
        }
    }
}

/// The result of reading a settings file
struct SettingsLoadResult<T> {
    /// What was read. nil if the file does not exist or could not be read at all.
    var value: T?
    var issue: SettingsLoadIssue?
}

/// Collects the items skipped while decoding, so the file can be backed up before it is saved again.
final class SettingsDecodeReport: @unchecked Sendable {
    private let lock = NSLock()
    private var _skipped: [String] = []

    var skipped: [String] {
        lock.lock(); defer { lock.unlock() }
        return _skipped
    }

    func skip(_ what: String) {
        lock.lock(); _skipped.append(what); lock.unlock()
    }
}

extension CodingUserInfoKey {
    static let settingsDecodeReport = CodingUserInfoKey(rawValue: "GesturesForMacOS.settingsDecodeReport")!
}

/// Always succeeds, so a list can move past an item that could not be read
private struct SkippedItem: Decodable {
    init(from decoder: Decoder) throws {}
}

/// Reading lists item by item: an item that cannot be read is skipped (and reported), the rest are kept.
enum LossyDecoding {
    static func items<T: Decodable>(_ type: T.Type, from container: inout UnkeyedDecodingContainer,
                                    userInfo: [CodingUserInfoKey: Any], what: String) -> [T] {
        var out: [T] = []
        var index = 0
        while !container.isAtEnd {
            do {
                out.append(try container.decode(T.self))
            } catch {
                (userInfo[.settingsDecodeReport] as? SettingsDecodeReport)?
                    .skip("\(what) #\(index + 1): \(SettingsFile.describe(error))")
                // Move past the item. If even that fails, stop rather than loop forever.
                if (try? container.decode(SkippedItem.self)) == nil { break }
            }
            index += 1
        }
        return out
    }
}

extension KeyedDecodingContainer {
    /// A list read item by item. Returns nil if the key is missing or null.
    func decodeLossyList<T: Decodable>(_ type: T.Type, forKey key: Key,
                                       userInfo: [CodingUserInfoKey: Any], what: String) throws -> [T]? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        var c = try nestedUnkeyedContainer(forKey: key)
        return LossyDecoding.items(type, from: &c, userInfo: userInfo, what: what)
    }
}

/// A top-level list in a settings file, read item by item
struct LossyList<T: Decodable>: Decodable {
    var items: [T]
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        items = LossyDecoding.items(T.self, from: &c, userInfo: decoder.userInfo, what: "item")
    }
}

/// Reading and writing the settings files safely.
/// - An item that cannot be read is skipped and the others are loaded. A copy of the original file
///   is kept before anything is saved, so the skipped items are not lost.
/// - A file that cannot be read at all (damaged) is moved aside under a new name.
/// - If the original could not be kept aside, the file is locked: nothing is saved to it in this run.
enum SettingsFile {
    private final class Locked: @unchecked Sendable {
        let lock = NSLock()
        var urls: Set<String> = []
    }
    private static let locked = Locked()

    /// True if saving to this file is blocked in this run, to protect the original
    static func isReadOnly(_ url: URL) -> Bool {
        locked.lock.lock(); defer { locked.lock.unlock() }
        return locked.urls.contains(url.standardizedFileURL.path)
    }

    static func setReadOnly(_ url: URL, _ on: Bool) {
        locked.lock.lock(); defer { locked.lock.unlock() }
        if on { locked.urls.insert(url.standardizedFileURL.path) } else { locked.urls.remove(url.standardizedFileURL.path) }
    }

    /// Reads a list of items. Damaged items are skipped; see the notes on SettingsFile.
    static func loadList<T: Decodable>(_ type: T.Type, from url: URL) -> SettingsLoadResult<[T]> {
        let fm = FileManager.default
        setReadOnly(url, false)
        guard fm.fileExists(atPath: url.path) else { return SettingsLoadResult(value: nil, issue: nil) }

        guard let data = try? Data(contentsOf: url) else {
            // It exists but cannot be opened (e.g. permissions). Saving now would overwrite it.
            let copy = keepCopy(of: url, tag: "unreadable", move: false)
            setReadOnly(url, true)
            DebugLog.write("Could not open \(url.lastPathComponent). Changes will not be saved in this run."
                           + (copy.map { " Kept a copy as \($0.lastPathComponent)" } ?? ""))
            return SettingsLoadResult(value: nil, issue: SettingsLoadIssue(kind: .unreadable, file: url, backup: copy, readOnly: true))
        }

        let report = SettingsDecodeReport()
        let decoder = JSONDecoder()
        decoder.userInfo[.settingsDecodeReport] = report
        do {
            let list = try decoder.decode(LossyList<T>.self, from: data).items
            let skipped = report.skipped
            guard !skipped.isEmpty else { return SettingsLoadResult(value: list, issue: nil) }
            for s in skipped { DebugLog.write("Skipped in \(url.lastPathComponent): \(s)") }
            // Keep the original before anything is saved, so the skipped items are not lost
            let copy = keepCopy(of: url, tag: "backup", move: false)
            if let copy {
                DebugLog.write("Read \(list.count) items from \(url.lastPathComponent), skipped \(skipped.count). Kept a copy as \(copy.lastPathComponent)")
            } else {
                setReadOnly(url, true)
                DebugLog.write("Read \(list.count) items from \(url.lastPathComponent), skipped \(skipped.count). Could not keep a copy, so changes will not be saved in this run.")
            }
            return SettingsLoadResult(value: list, issue: SettingsLoadIssue(kind: .skippedItems(skipped.count), file: url,
                                                                            backup: copy, readOnly: copy == nil))
        } catch {
            if let moved = keepCopy(of: url, tag: "unreadable", move: true) {
                DebugLog.write("Could not read \(url.lastPathComponent) (\(describe(error))). Moved it aside as \(moved.lastPathComponent)")
                return SettingsLoadResult(value: nil, issue: SettingsLoadIssue(kind: .unreadable, file: url, backup: moved, readOnly: false))
            }
            setReadOnly(url, true)
            DebugLog.write("Could not read \(url.lastPathComponent) (\(describe(error))), and could not move it aside. Changes will not be saved in this run.")
            return SettingsLoadResult(value: nil, issue: SettingsLoadIssue(kind: .unreadable, file: url, backup: nil, readOnly: true))
        }
    }

    static func save<T: Encodable>(_ value: T, to url: URL) {
        if isReadOnly(url) {
            DebugLog.write("Not saving \(url.lastPathComponent): the original could not be read or kept aside")
            return
        }
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            DebugLog.write("Could not save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Copies (or moves) the file next to itself with a time stamp. Returns the new location, or nil on failure.
    static func keepCopy(of url: URL, tag: String, move: Bool) -> URL? {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let name = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.isEmpty ? "json" : url.pathExtension
        let folder = url.deletingLastPathComponent()
        var target = folder.appendingPathComponent("\(name)-\(tag)-\(stamp).\(ext)")
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name)-\(tag)-\(stamp)-\(n).\(ext)")
            n += 1
        }
        do {
            if move { try fm.moveItem(at: url, to: target) } else { try fm.copyItem(at: url, to: target) }
            return target
        } catch {
            return nil
        }
    }

    /// A short, readable description of a decoding error, for the log
    static func describe(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return error.localizedDescription }
        func path(_ c: DecodingError.Context) -> String {
            c.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        }
        switch e {
        case .keyNotFound(let key, let c): return "missing \"\(key.stringValue)\" at \(path(c))"
        case .typeMismatch(_, let c): return "wrong type at \(path(c)): \(c.debugDescription)"
        case .valueNotFound(_, let c): return "missing value at \(path(c))"
        case .dataCorrupted(let c): return "invalid at \(path(c)): \(c.debugDescription)"
        @unknown default: return error.localizedDescription
        }
    }
}
