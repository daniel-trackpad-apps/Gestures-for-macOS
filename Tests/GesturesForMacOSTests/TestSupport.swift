import XCTest
@testable import GesturesForMacOS

/// Every test works in its own temporary folder, never in the real settings folder.
@MainActor
class SettingsTestCase: XCTestCase {
    var folder: URL!

    override func setUp() async throws {
        try await super.setUp()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GesturesForMacOSTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        AppPaths.supportOverride = folder
    }

    override func tearDown() async throws {
        // Restore permissions changed by a test, then clean up
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        if let items = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            for item in items {
                try? FileManager.default.setAttributes([.posixPermissions: 0o644],
                                                       ofItemAtPath: folder.appendingPathComponent(item).path)
            }
        }
        try? FileManager.default.removeItem(at: folder)
        AppPaths.supportOverride = nil
        try await super.tearDown()
    }

    var appsURL: URL { folder.appendingPathComponent("apps.json") }
    var customURL: URL { folder.appendingPathComponent("custom-gestures.json") }

    func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    /// Files in the test folder whose name starts with the prefix (backups)
    func files(startingWith prefix: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(prefix) }.sorted()
    }

    func json(_ url: URL) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    }
}
