import XCTest
@testable import GesturesForMacOS

@MainActor
final class LinkedGroupTests: SettingsTestCase {

    private func mapping(_ gesture: String, _ title: String) -> Mapping {
        Mapping(gestureID: gesture, action: GestureAction(kind: .shortcut, title: title, keyCode: 1, flags: Fixtures.cmd))
    }

    private func makeStore() -> AppStore {
        let store = AppStore(folder: folder)
        store.apps = [
            AppEntry(bundleID: "com.example.safari", name: "Safari", path: "/S.app",
                     mappings: [mapping("swipe-3-left", "Back")],
                     linked: [LinkedApp(bundleID: "com.example.chrome", name: "Chrome", path: "/C.app"),
                              LinkedApp(bundleID: "com.example.edge", name: "Edge", path: "/E.app")]),
            AppEntry(bundleID: "com.example.mail", name: "Mail", path: "/M.app",
                     mappings: [mapping("swipe-3-up", "Archive")],
                     linked: [LinkedApp(bundleID: "com.example.outlook", name: "Outlook", path: "/O.app")]),
            AppEntry(bundleID: "com.example.notes", name: "Notes", path: "/N.app", mappings: [mapping("tap-3-tap", "New")]),
        ]
        store.save()
        return store
    }

    func testRemovingMainAppKeepsGesturesForLinkedApps() throws {
        let store = makeStore()
        XCTAssertEqual(store.linkedAppNames(of: "com.example.safari"), ["Chrome", "Edge"])
        store.removeApp("com.example.safari")

        XCTAssertNil(store.app("com.example.safari"))
        XCTAssertNil(store.owner(of: "com.example.safari"))
        let chrome = try XCTUnwrap(store.app("com.example.chrome"))
        XCTAssertEqual(chrome.name, "Chrome")
        XCTAssertEqual(chrome.path, "/C.app")
        XCTAssertEqual(chrome.mappings.map(\.action.title), ["Back"])
        XCTAssertEqual(chrome.linked.map(\.bundleID), ["com.example.edge"])
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.edge", gestureID: "swipe-3-left")?.title, "Back")
        // Same position in the list
        XCTAssertEqual(store.apps.map(\.bundleID), ["com.example.chrome", "com.example.mail", "com.example.notes"])
        // And saved
        XCTAssertEqual(AppStore(folder: folder).apps, store.apps)
    }

    func testRemovingAppWithoutLinkedAppsRemovesIt() {
        let store = makeStore()
        XCTAssertEqual(store.linkedAppNames(of: "com.example.notes"), [])
        store.removeApp("com.example.notes")
        XCTAssertEqual(store.apps.map(\.bundleID), ["com.example.safari", "com.example.mail"])
    }

    func testLinkingAGroupLeaderBringsItsLinkedApps() throws {
        let store = makeStore()
        let impact = store.linkImpact(of: "com.example.mail", to: "com.example.safari")
        XCTAssertEqual(impact, LinkImpact(leavesGroupOf: nil, movingApps: ["Outlook"], replacesOwnGestures: true))

        XCTAssertTrue(store.link(bundleID: "com.example.mail", name: "Mail", path: "/M.app", to: "com.example.safari"))
        XCTAssertNil(store.app("com.example.mail"))
        let safari = try XCTUnwrap(store.app("com.example.safari"))
        XCTAssertEqual(safari.linked.map(\.bundleID),
                       ["com.example.chrome", "com.example.edge", "com.example.mail", "com.example.outlook"])
        XCTAssertEqual(store.effectiveAction(bundleID: "com.example.outlook", gestureID: "swipe-3-left")?.title, "Back")
        XCTAssertEqual(store.owner(of: "com.example.outlook")?.bundleID, "com.example.safari")
    }

    func testLinkingAMemberOfAnotherGroupMovesIt() throws {
        let store = makeStore()
        let impact = store.linkImpact(of: "com.example.outlook", to: "com.example.notes")
        XCTAssertEqual(impact, LinkImpact(leavesGroupOf: "Mail", movingApps: [], replacesOwnGestures: false))

        XCTAssertTrue(store.link(bundleID: "com.example.outlook", name: "Outlook", path: "/O.app", to: "com.example.notes"))
        XCTAssertEqual(store.app("com.example.mail")?.linked, [])
        XCTAssertEqual(store.app("com.example.notes")?.linked.map(\.bundleID), ["com.example.outlook"])
    }

    func testLinkingRefusesAppAlreadyInTheGroupOrTheGlobalEntry() {
        let store = makeStore()
        XCTAssertFalse(store.link(bundleID: "com.example.chrome", name: "Chrome", path: "", to: "com.example.safari"))
        XCTAssertFalse(store.link(bundleID: "com.example.safari", name: "Safari", path: "", to: "com.example.safari"))
        XCTAssertFalse(store.link(bundleID: globalAppID, name: "All", path: "", to: "com.example.safari"))
        XCTAssertFalse(store.link(bundleID: "com.example.x", name: "X", path: "", to: "com.example.missing"))
    }
}
