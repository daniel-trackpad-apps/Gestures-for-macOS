import Foundation

/// Reading and writing the settings files safely.
/// If a file exists but cannot be read (damaged, or written by a newer version), it is kept aside
/// under a new name before anything else is saved, so the user's gestures are never overwritten.
enum SettingsFile {
    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let name = url.deletingPathExtension().lastPathComponent
            let backup = url.deletingLastPathComponent().appendingPathComponent("\(name)-unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            DebugLog.write("Could not read \(url.lastPathComponent) (\(error.localizedDescription)). Kept a copy as \(backup.lastPathComponent)")
            return nil
        }
    }

    static func save<T: Encodable>(_ value: T, to url: URL) {
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            DebugLog.write("Could not save \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
