import XCTest
@testable import GesturesForMacOS

/// Shortcut names made from the keys (⌘1, F5, ⌘Space) are drawn as keys, and ordinary names are not
final class ShortcutTitleTests: XCTestCase {
    func testKeyNamesAreRecognized() {
        for t in ["⌘Q", "⌘1", "⌥⇧←", "F5", "F12", "⌃⌥⇧⌘F12", "⌘Space", "⌘רווח", "⌘[", "⇧⌘↩"] {
            XCTAssertEqual(ActionTitle.keys(in: t), t, t)
        }
    }

    func testOrdinaryNamesAreText() {
        for t in ["Back", "Close Tab", "A", "1", "Space", "Find", "סגור לשונית", "⌘", "Key 18", "מקש 18", "⌘QQ"] {
            XCTAssertNil(ActionTitle.keys(in: t), t)
        }
    }
}
