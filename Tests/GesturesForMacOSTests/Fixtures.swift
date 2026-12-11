import Foundation

/// Synthetic settings files in the formats written by each released version.
/// They follow the structure of the real files, with made-up apps and values (no user data).
enum Fixtures {
    // Flags as stored in the file (CGEventFlags raw values)
    static let cmd: UInt64 = 1 << 20      // 1048576
    static let shift: UInt64 = 1 << 17    // 131072
    static let ctrl: UInt64 = 1 << 18     // 262144
    static let option: UInt64 = 1 << 19   // 524288

    /// 2.0: no "linked" list. Keyboard shortcuts, a named shortcut and a menu item.
    static let apps_2_0 = """
    [
      {
        "bundleID": "*",
        "name": "All Apps",
        "path": "",
        "mappings": [
          {
            "id": "6F1C2D3E-4A5B-4C6D-8E9F-0A1B2C3D4E5F",
            "gestureID": "swipe-3-up",
            "action": { "kind": "shortcut", "title": "Mission Control", "keyCode": 126, "flags": 262144, "menuPath": [] }
          }
        ]
      },
      {
        "bundleID": "com.example.browser",
        "name": "Example Browser",
        "path": "/Applications/Example Browser.app",
        "mappings": [
          {
            "id": "11111111-2222-4333-8444-555555555555",
            "gestureID": "swipe-2-left",
            "action": { "kind": "shortcut", "title": "Back", "keyCode": 33, "flags": 1048576, "menuPath": [] }
          },
          {
            "id": "11111111-2222-4333-8444-666666666666",
            "gestureID": "pinch-2-in",
            "action": { "kind": "shortcut", "title": "Custom keyboard shortcut", "shortcutName": "Zoom Out", "keyCode": 27, "flags": 1048576, "menuPath": [] }
          },
          {
            "id": "11111111-2222-4333-8444-777777777777",
            "gestureID": "tap-3-tap",
            "action": { "kind": "menu", "title": "Show All Tabs", "keyCode": 0, "flags": 0, "menuPath": ["View", "Show All Tabs"] }
          }
        ]
      },
      {
        "bundleID": "com.example.editor",
        "name": "Example Editor",
        "path": "/Applications/Example Editor.app",
        "mappings": []
      }
    ]
    """

    /// 2.1 to 2.4.1: adds "linked", media keys (marked in menuPath), custom gestures and edge slides.
    static let apps_2_4_1 = """
    [
      {
        "bundleID": "*",
        "name": "All Apps",
        "path": "",
        "linked": [],
        "mappings": [
          {
            "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000001",
            "gestureID": "swipe-4-up",
            "action": { "kind": "shortcut", "title": "Volume Up", "keyCode": 0, "flags": 0, "menuPath": ["media", "volumeUp"] }
          },
          {
            "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000002",
            "gestureID": "slide-1-rup",
            "action": { "kind": "shortcut", "title": "Brightness Up", "keyCode": 0, "flags": 0, "menuPath": ["media", "brightnessUp"] }
          }
        ]
      },
      {
        "bundleID": "com.example.browser",
        "name": "Example Browser",
        "path": "/Applications/Example Browser.app",
        "linked": [
          { "bundleID": "com.example.browser2", "name": "Second Browser", "path": "/Applications/Second Browser.app" },
          { "bundleID": "com.example.browser3", "name": "Third Browser", "path": "/Applications/Third Browser.app" }
        ],
        "mappings": [
          {
            "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000003",
            "gestureID": "swipe-3-left",
            "action": { "kind": "shortcut", "title": "Tab to the Left", "keyCode": 33, "flags": 1179648, "menuPath": [] }
          },
          {
            "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000004",
            "gestureID": "custom-2-ab12cd34",
            "action": { "kind": "menu", "title": "Downloads", "keyCode": 0, "flags": 0, "menuPath": ["Window", "Downloads"] }
          },
          {
            "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000005",
            "gestureID": "corner-1-tr",
            "action": { "kind": "shortcut", "title": "Custom keyboard shortcut", "shortcutName": "Paste Without Formatting", "keyCode": 9, "flags": 1703936, "menuPath": [] }
          }
        ]
      },
      {
        "bundleID": "com.example.notes",
        "name": "Example Notes",
        "path": "/Applications/Example Notes.app",
        "linked": [],
        "mappings": [
          {
            "id": "AAAAAAAA-BBBB-4CCC-8DDD-000000000006",
            "gestureID": "edge-1-left",
            "action": { "kind": "menu", "title": "New Note", "keyCode": 0, "flags": 0, "menuPath": ["File", "New Note"] }
          }
        ]
      }
    ]
    """

    static func points(_ n: Int, x0: Float, y0: Float, dx: Float, dy: Float) -> String {
        (0..<n).map { i in
            "{ \"x\": \(x0 + dx * Float(i)), \"y\": \(y0 + dy * Float(i)) }"
        }.joined(separator: ", ")
    }

    /// custom-gestures.json, the same format in 2.0 to 2.4.1
    static var customGestures: String {
        let a = points(32, x0: 0.2, y0: 0.2, dx: 0.015, dy: 0.01)
        let b = points(32, x0: 0.21, y0: 0.2, dx: 0.015, dy: 0.011)
        let c = points(32, x0: 0.95, y0: 0.1, dx: 0, dy: 0.02)
        return """
        [
          { "id": "ab12cd34", "name": "Diagonal", "fingers": 2, "positional": false,
            "templates": [[\(a)], [\(b)], [\(a)]], "shapeTolerance": 0.2, "positionTolerance": 0.12 },
          { "id": "ef56ab78", "name": "Right edge", "fingers": 1, "positional": true,
            "templates": [[\(c)], [\(c)], [\(c)]], "shapeTolerance": 0.16, "positionTolerance": 0.15 }
        ]
        """
    }

    /// Keys that version 2.4.1 knows, per object type. A file saved by a newer version must use only these.
    static let appKeys: Set<String> = ["bundleID", "name", "path", "mappings", "linked"]
    static let mappingKeys: Set<String> = ["id", "gestureID", "action"]
    static let actionKeys: Set<String> = ["kind", "title", "shortcutName", "keyCode", "flags", "menuPath"]
    static let linkedKeys: Set<String> = ["bundleID", "name", "path"]
    static let customKeys: Set<String> = ["id", "name", "fingers", "positional", "templates", "shapeTolerance", "positionTolerance"]
    static let pointKeys: Set<String> = ["x", "y"]
}
