import XCTest
@testable import GesturesForMacOS

@MainActor
final class SettingsLoadingTests: SettingsTestCase {

    func testTestsUseTemporaryFolder() {
        XCTAssertEqual(AppPaths.support, folder)
        XCTAssertFalse(AppPaths.support.path.contains("Application Support"))
    }

    // MARK: Formats of released versions

    func testLoadsVersion2_0Format() throws {
        try write(Fixtures.apps_2_0, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertNil(store.loadIssue)
        XCTAssertEqual(store.apps.map(\.bundleID), ["*", "com.example.browser", "com.example.editor"])
        let browser = try XCTUnwrap(store.app("com.example.browser"))
        XCTAssertEqual(browser.linked, [])
        XCTAssertEqual(browser.mappings.count, 3)
        XCTAssertEqual(browser.mappings[0].id, UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        XCTAssertEqual(browser.mappings[0].action.keyCode, 33)
        XCTAssertEqual(browser.mappings[0].action.flags, Fixtures.cmd)
        XCTAssertEqual(browser.mappings[1].action.shortcutName, "Zoom Out")
        XCTAssertEqual(browser.mappings[2].action.kind, .menu)
        XCTAssertEqual(browser.mappings[2].action.menuPath, ["View", "Show All Tabs"])
        XCTAssertTrue(browser.mappings.allSatisfy { $0.action.isRunnable })
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.editor", gestureID: "swipe-3-up")?.title, "Mission Control")
        XCTAssertEqual(files(startingWith: "apps-"), [], "no backup for a file that was read in full")
    }

    func testLoadsVersion2_4_1Format() throws {
        try write(Fixtures.apps_2_4_1, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertNil(store.loadIssue)
        XCTAssertEqual(store.apps.count, 3)
        let browser = try XCTUnwrap(store.app("com.example.browser"))
        XCTAssertEqual(browser.linked.map(\.bundleID), ["com.example.browser2", "com.example.browser3"])
        XCTAssertEqual(store.owner(of: "com.example.browser3")?.bundleID, "com.example.browser")
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.browser2", gestureID: "swipe-3-left")?.flags,
                       Fixtures.cmd | Fixtures.shift)
        let global = try XCTUnwrap(store.app(globalAppID))
        XCTAssertEqual(global.mappings[0].action.mediaKey, .volumeUp)
        XCTAssertEqual(global.mappings[1].action.mediaKey, .brightnessUp)
        XCTAssertEqual(browser.mappings[2].action.flags, Fixtures.cmd | Fixtures.shift | Fixtures.option)
        XCTAssertEqual(files(startingWith: "apps-"), [])
    }

    func testLoadsCustomGestures() throws {
        try write(Fixtures.customGestures, to: customURL)
        let store = CustomGestureStore(folder: folder)
        XCTAssertNil(store.loadIssue)
        XCTAssertEqual(store.items.map(\.id), ["ab12cd34", "ef56ab78"])
        XCTAssertEqual(store.items[0].templates.count, 3)
        XCTAssertEqual(store.items[0].templates[0].count, 32)
        XCTAssertEqual(store.items[0].shapeTolerance, 0.2)
        XCTAssertEqual(store.items[1].positional, true)
        XCTAssertEqual(store.items[1].positionTolerance, 0.15)
    }

    func testMissingFileLoadsEmptyWithoutIssue() {
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.apps, [])
        XCTAssertNil(store.loadIssue)
        XCTAssertFalse(store.isReadOnly)
    }

    // MARK: Damaged files

    func testCorruptFileIsMovedAsideAndReported() throws {
        try write("[ { \"bundleID\": ", to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.apps, [])
        let issue = try XCTUnwrap(store.loadIssue)
        XCTAssertEqual(issue.kind, .unreadable)
        XCTAssertFalse(issue.readOnly)
        let backup = try XCTUnwrap(issue.backup)
        XCTAssertTrue(backup.lastPathComponent.hasPrefix("apps-unreadable-"))
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "[ { \"bundleID\": ")
        XCTAssertFalse(FileManager.default.fileExists(atPath: appsURL.path))
        XCTAssertFalse(issue.message.isEmpty)
        // Saving works again afterwards
        store.ensureGlobal()
        XCTAssertTrue(FileManager.default.fileExists(atPath: appsURL.path))
    }

    func testWrongTopLevelTypeIsUnreadable() throws {
        try write("{ \"apps\": [] }", to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.loadIssue?.kind, .unreadable)
    }

    func testFileThatCannotBeMovedAsideIsNeverOverwritten() throws {
        let original = "not json at all"
        try write(original, to: appsURL)
        // A folder without write permission: the file cannot be moved aside
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        let store = AppStore(folder: folder)
        let issue = try XCTUnwrap(store.loadIssue)
        XCTAssertEqual(issue.kind, .unreadable)
        XCTAssertTrue(issue.readOnly)
        XCTAssertNil(issue.backup)
        XCTAssertTrue(store.isReadOnly)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        // Saving is blocked in this run, even now that the folder is writable again
        store.ensureGlobal()
        XCTAssertEqual(try String(contentsOf: appsURL, encoding: .utf8), original)
        XCTAssertEqual(files(startingWith: "apps-"), [])
    }

    func testFileThatCannotBeOpenedIsNeverOverwritten() throws {
        try write(Fixtures.apps_2_0, to: appsURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: appsURL.path)
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.loadIssue?.kind, .unreadable)
        XCTAssertEqual(store.loadIssue?.readOnly, true)
        store.ensureGlobal()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: appsURL.path)
        XCTAssertEqual(try String(contentsOf: appsURL, encoding: .utf8), Fixtures.apps_2_0)
    }

    func testMissingOptionalFieldsGetDefaults() throws {
        try write("""
        [ { "bundleID": "com.example.a",
            "mappings": [
              { "gestureID": "swipe-3-down", "action": { "kind": "shortcut", "keyCode": 13, "flags": 1048576 } },
              { "gestureID": "swipe-3-up", "action": { "kind": "menu", "menuPath": ["File", "Close"] } }
            ] } ]
        """, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertNil(store.loadIssue)
        let a = try XCTUnwrap(store.app("com.example.a"))
        XCTAssertEqual(a.name, "com.example.a")
        XCTAssertEqual(a.path, "")
        XCTAssertEqual(a.linked, [])
        XCTAssertEqual(a.mappings.count, 2)
        XCTAssertEqual(a.mappings[0].action.title, "")
        XCTAssertEqual(a.mappings[0].action.menuPath, [])
        XCTAssertEqual(a.mappings[1].action.keyCode, 0)
        XCTAssertEqual(a.mappings[1].action.flags, 0)
        XCTAssertNotEqual(a.mappings[0].id, a.mappings[1].id)
    }

    func testMissingEssentialFieldSkipsOnlyThatItem() throws {
        try write("""
        [ { "name": "No identifier", "path": "" },
          { "bundleID": "com.example.ok", "name": "OK", "path": "",
            "mappings": [ { "action": { "kind": "shortcut", "title": "No gesture", "keyCode": 1, "flags": 0, "menuPath": [] } } ] } ]
        """, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.apps.map(\.bundleID), ["com.example.ok"])
        XCTAssertEqual(store.apps[0].mappings, [])
        XCTAssertEqual(store.loadIssue?.kind, .skippedItems(2))
    }

    func testUnknownKindIsKeptButNeverPerformed() throws {
        try write("""
        [ { "bundleID": "*", "name": "All Apps", "path": "", "linked": [],
            "mappings": [ { "id": "AAAAAAAA-BBBB-4CCC-8DDD-00000000000A", "gestureID": "swipe-3-down",
                            "action": { "kind": "shortcut", "title": "Global", "keyCode": 13, "flags": 1048576, "menuPath": [] } } ] },
          { "bundleID": "com.example.a", "name": "A", "path": "", "linked": [],
            "mappings": [ { "id": "AAAAAAAA-BBBB-4CCC-8DDD-00000000000B", "gestureID": "swipe-3-down",
                            "action": { "kind": "openApp", "title": "From the future", "keyCode": 0, "flags": 0, "menuPath": [] } },
                          { "id": "AAAAAAAA-BBBB-4CCC-8DDD-00000000000C", "gestureID": "swipe-3-up",
                            "action": { "kind": "shortcut", "title": "Normal", "keyCode": 1, "flags": 0, "menuPath": [] } } ] } ]
        """, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertNil(store.loadIssue, "an unknown type is not a damaged item")
        let a = try XCTUnwrap(store.app("com.example.a"))
        XCTAssertEqual(a.mappings.count, 2)
        XCTAssertFalse(a.mappings[0].action.isRunnable)
        XCTAssertEqual(a.mappings[0].action.unknownKind, "openApp")
        // Not performed, and does not fall back to the global action
        XCTAssertNil(store.effectiveAction(bundleID: "com.example.a", gestureID: "swipe-3-down"))
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.a", gestureID: "swipe-3-up")?.title, "Normal")
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.other", gestureID: "swipe-3-down")?.title, "Global")

        // Saved back unchanged
        store.renameApp("com.example.a", name: "A2")
        let saved = try XCTUnwrap(try json(appsURL) as? [[String: Any]])
        let mappings = try XCTUnwrap(saved[1]["mappings"] as? [[String: Any]])
        XCTAssertEqual((mappings[0]["action"] as? [String: Any])?["kind"] as? String, "openApp")
        XCTAssertEqual(AppStore(folder: folder).app("com.example.a")?.mappings[0].action.unknownKind, "openApp")
    }

    func testUnknownSystemKeyIsNeverPerformed() throws {
        try write("""
        [ { "bundleID": "*", "name": "All Apps", "path": "",
            "mappings": [ { "id": "AAAAAAAA-BBBB-4CCC-8DDD-00000000000D", "gestureID": "swipe-4-down",
                            "action": { "kind": "shortcut", "title": "New key", "keyCode": 0, "flags": 0, "menuPath": ["media", "launchpad"] } },
                          { "id": "AAAAAAAA-BBBB-4CCC-8DDD-00000000000E", "gestureID": "swipe-4-up",
                            "action": { "kind": "shortcut", "title": "Mute", "keyCode": 0, "flags": 0, "menuPath": ["media", "mute"] } } ] } ]
        """, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertNil(store.loadIssue)
        XCTAssertEqual(store.apps[0].mappings.count, 2)
        // Would otherwise type the key with code 0 ("A")
        XCTAssertNil(store.effectiveAction(bundleID: "com.example.any", gestureID: "swipe-4-down"))
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.any", gestureID: "swipe-4-up")?.mediaKey, .mute)
    }

    func testOneBadItemAmongGoodOnesIsSkippedAndBackedUp() throws {
        try write("""
        [ { "bundleID": "com.example.a", "name": "A", "path": "", "linked": [],
            "mappings": [
              { "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000001", "gestureID": "swipe-3-up",
                "action": { "kind": "shortcut", "title": "Good", "keyCode": 1, "flags": 1048576, "menuPath": [] } },
              { "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000002", "gestureID": "swipe-3-down",
                "action": { "kind": "shortcut", "title": "Bad key", "keyCode": 500, "flags": 0, "menuPath": [] } },
              { "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000003", "gestureID": "swipe-3-left",
                "action": { "kind": "shortcut", "title": "Good too", "keyCode": 2, "flags": 0, "menuPath": [] } } ] },
          { "bundleID": "com.example.b", "name": "B", "path": "", "mappings": "not a list" },
          { "bundleID": "com.example.c", "name": "C", "path": "", "linked": [] } ]
        """, to: appsURL)
        let originalData = try Data(contentsOf: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.apps.map(\.bundleID), ["com.example.a", "com.example.c"])
        XCTAssertEqual(store.apps[0].mappings.map(\.action.title), ["Good", "Good too"])
        let issue = try XCTUnwrap(store.loadIssue)
        XCTAssertEqual(issue.kind, .skippedItems(2))
        XCTAssertFalse(issue.readOnly)
        let backup = try XCTUnwrap(issue.backup)
        XCTAssertTrue(backup.lastPathComponent.hasPrefix("apps-backup-"))
        // The backup holds the original. The file is saved once without the skipped items,
        // so the next launch does not make another backup.
        XCTAssertEqual(try Data(contentsOf: backup), originalData)
        XCTAssertNotEqual(try Data(contentsOf: appsURL), originalData)
        let reloaded = AppStore(folder: folder)
        XCTAssertNil(reloaded.loadIssue, "no new backup or message on the next launch")
        XCTAssertEqual(reloaded.apps.map(\.bundleID), ["com.example.a", "com.example.c"])
        store.renameApp("com.example.c", name: "C2")
        XCTAssertEqual(try Data(contentsOf: backup), originalData, "the backup is never touched by saving")
    }

    func testOutOfRangeActionsAreRejected() throws {
        func action(_ body: String) -> String {
            """
            { "id": "\(UUID().uuidString)", "gestureID": "swipe-3-up", "action": { \(body) } }
            """
        }
        let bad = [
            action(#""kind": "menu", "title": "Empty", "keyCode": 0, "flags": 0, "menuPath": []"#),
            action(#""kind": "menu", "title": "Too deep", "keyCode": 0, "flags": 0, "menuPath": ["1","2","3","4","5","6","7","8","9"]"#),
            action(#""kind": "shortcut", "title": "Key", "keyCode": 128, "flags": 0, "menuPath": []"#),
            action(#""kind": "shortcut", "title": "Flags", "keyCode": 1, "flags": 8388608, "menuPath": []"#),
            action(#""kind": "shortcut", "title": "Negative", "keyCode": -1, "flags": 0, "menuPath": []"#),
        ]
        let good = [
            action(#""kind": "menu", "title": "Eight", "keyCode": 0, "flags": 0, "menuPath": ["1","2","3","4","5","6","7","8"]"#),
            action(#""kind": "shortcut", "title": "Max key", "keyCode": 127, "flags": 1966080, "menuPath": []"#),
            action(#""kind": "shortcut", "title": "Mute", "keyCode": 0, "flags": 0, "menuPath": ["media", "mute"]"#),
        ]
        try write("""
        [ { "bundleID": "com.example.a", "name": "A", "path": "", "mappings": [ \((bad + good).joined(separator: ",")) ] } ]
        """, to: appsURL)
        let store = AppStore(folder: folder)
        XCTAssertEqual(store.apps[0].mappings.map(\.action.title), ["Eight", "Max key", "Mute"])
        XCTAssertEqual(store.loadIssue?.kind, .skippedItems(bad.count))
    }

    func testCustomGestureValuesAreChecked() throws {
        let p = Fixtures.points(32, x0: 0.2, y0: 0.2, dx: 0.01, dy: 0.01)
        try write("""
        [ { "id": "good0001", "name": "Good", "fingers": 2, "positional": false, "templates": [[\(p)]], "shapeTolerance": 0.2, "positionTolerance": 0.12 },
          { "id": "wide0001", "name": "Too wide", "fingers": 2, "positional": false, "templates": [[\(p)]], "shapeTolerance": 100, "positionTolerance": -5 },
          { "id": "zero0001", "name": "No fingers", "fingers": 0, "positional": false, "templates": [[\(p)]], "shapeTolerance": 0.2, "positionTolerance": 0.12 },
          { "id": "none0001", "name": "No recordings", "fingers": 2, "positional": false, "templates": [], "shapeTolerance": 0.2, "positionTolerance": 0.12 },
          { "id": "far00001", "name": "Far away", "fingers": 2, "positional": false, "templates": [[{ "x": 1e9, "y": 0 }, { "x": 0, "y": 0 }]], "shapeTolerance": 0.2, "positionTolerance": 0.12 },
          { "id": "old00001", "fingers": 3, "templates": [[\(p)]] } ]
        """, to: customURL)
        let store = CustomGestureStore(folder: folder)
        XCTAssertEqual(store.items.map(\.id), ["good0001", "wide0001", "old00001"])
        XCTAssertEqual(store.items[1].shapeTolerance, CustomGesture.shapeToleranceRange.upperBound)
        XCTAssertEqual(store.items[1].positionTolerance, CustomGesture.positionToleranceRange.lowerBound)
        XCTAssertEqual(store.items[2].name, "")
        XCTAssertEqual(store.items[2].positional, false)
        XCTAssertEqual(store.loadIssue?.kind, .skippedItems(3))
        XCTAssertNotNil(store.loadIssue?.backup)
    }

    // MARK: Saving

    func testRoundTripKeepsEverything() throws {
        try write(Fixtures.apps_2_4_1, to: appsURL)
        let first = AppStore(folder: folder)
        first.save()
        let second = AppStore(folder: folder)
        XCTAssertEqual(first.apps, second.apps)

        try write(Fixtures.customGestures, to: customURL)
        let c1 = CustomGestureStore(folder: folder)
        let data = try JSONEncoder().encode(c1.items)
        XCTAssertEqual(try JSONDecoder().decode([CustomGesture].self, from: data), c1.items)
    }

    func testEncodeThenDecodeIsEqual() throws {
        let entries = [
            AppEntry(bundleID: "com.example.a", name: "A", path: "/A.app",
                     mappings: [Mapping(gestureID: "swipe-3-up", action: GestureAction(kind: .menu, title: "M", menuPath: ["File", "Close"])),
                                Mapping(gestureID: "tap-3-tap", action: GestureAction(kind: .shortcut, title: "S", shortcutName: "Name", keyCode: 12, flags: Fixtures.cmd)),
                                Mapping(gestureID: "swipe-4-up", action: MediaKey.playPause.action)],
                     linked: [LinkedApp(bundleID: "com.example.b", name: "B", path: "/B.app")]),
        ]
        let decoded = try JSONDecoder().decode([AppEntry].self, from: JSONEncoder().encode(entries))
        XCTAssertEqual(decoded, entries)
    }

    /// A file saved by this version must be readable by 2.4.1: no keys that 2.4.1 does not know,
    /// and every key 2.4.1 requires is present.
    func testSavedFileUsesOnly2_4_1Keys() throws {
        try write(Fixtures.apps_2_4_1, to: appsURL)
        let store = AppStore(folder: folder)
        store.setMapping("com.example.notes", gestureID: "tap-3-tap",
                         action: GestureAction(kind: .shortcut, title: "Plain", keyCode: 1, flags: 0))
        let apps = try XCTUnwrap(try json(appsURL) as? [[String: Any]])
        for app in apps {
            XCTAssertEqual(Set(app.keys), Fixtures.appKeys)
            for m in try XCTUnwrap(app["mappings"] as? [[String: Any]]) {
                XCTAssertEqual(Set(m.keys), Fixtures.mappingKeys)
                let action = try XCTUnwrap(m["action"] as? [String: Any])
                XCTAssertTrue(Set(action.keys).isSubset(of: Fixtures.actionKeys), "\(action.keys)")
                // Required in 2.4.1 (only shortcutName is optional there)
                XCTAssertTrue(Fixtures.actionKeys.subtracting(["shortcutName"]).isSubset(of: Set(action.keys)))
            }
            for l in try XCTUnwrap(app["linked"] as? [[String: Any]]) {
                XCTAssertEqual(Set(l.keys), Fixtures.linkedKeys)
            }
        }

        try write(Fixtures.customGestures, to: customURL)
        let custom = CustomGestureStore(folder: folder)
        custom.rename("ab12cd34", to: "Renamed")
        let list = try XCTUnwrap(try json(customURL) as? [[String: Any]])
        for g in list {
            XCTAssertEqual(Set(g.keys), Fixtures.customKeys)
            for t in try XCTUnwrap(g["templates"] as? [[[String: Any]]]) {
                for point in t { XCTAssertEqual(Set(point.keys), Fixtures.pointKeys) }
            }
        }
    }
}
