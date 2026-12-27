import XCTest
@testable import GesturesForMacOS

@MainActor
final class ExcludedAppsTests: SettingsTestCase {
    func testAddRemoveAndReload() {
        let store = ExcludedAppsStore(folder: folder)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.add(bundleID: "com.example.game", name: "Game", path: "/Game.app"))
        XCTAssertFalse(store.add(bundleID: "com.example.game", name: "Game", path: "/Game.app"), "no duplicates")
        XCTAssertFalse(store.add(bundleID: globalAppID, name: "All", path: ""))
        XCTAssertFalse(store.add(bundleID: "", name: "None", path: ""))

        let again = ExcludedAppsStore(folder: folder)
        XCTAssertEqual(again.ids, ["com.example.game"])
        again.remove("com.example.game")
        XCTAssertTrue(ExcludedAppsStore(folder: folder).items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: appsURL.path), "apps.json is not touched")
    }

    /// In an excluded app the gestures for all apps do nothing, and its own gestures still work
    func testOnlyOwnGesturesInExcludedApp() {
        let store = AppStore(folder: folder)
        store.ensureGlobal()
        store.apps.append(AppEntry(bundleID: "com.example.game", name: "Game", path: "/Game.app"))
        store.setMapping(globalAppID, gestureID: "swipe-3-up", action: GestureAction(kind: .shortcut, title: "Global"))
        store.setMapping(globalAppID, gestureID: "swipe-3-down", action: GestureAction(kind: .shortcut, title: "Global"))
        store.setMapping("com.example.game", gestureID: "swipe-3-up", action: GestureAction(kind: .shortcut, title: "Own"))
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.game", gestureID: "swipe-3-up", useGlobal: false)?.title, "Own")
        XCTAssertNil(store.effectiveAction(bundleID: "com.example.game", gestureID: "swipe-3-down", useGlobal: false))
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.game", gestureID: "swipe-3-down")?.title, "Global")
    }

    /// The trackpad engine claims a global edge slide everywhere except in an excluded app, unless it is the app's own
    func testEngineInExcludedApp() {
        func slides(in app: String) -> Bool {
            let engine = StrokeEngine()
            engine.configure(customs: [], mappedByApp: [globalAppID: ["slide-1-rup"], "com.example.own": ["slide-1-rup"]],
                             excluded: ["com.example.game", "com.example.own"])
            engine.setFrontApp(app)
            engine.frame([(x: 0.98, y: 0.3)], 0)
            engine.frame([(x: 0.98, y: 0.5)], 0.1)
            return engine.consumed
        }
        XCTAssertTrue(slides(in: "com.example.other"))
        XCTAssertFalse(slides(in: "com.example.game"))
        XCTAssertTrue(slides(in: "com.example.own"))
    }
}
