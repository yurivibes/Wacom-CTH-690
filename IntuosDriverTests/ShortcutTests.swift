import XCTest
import CoreGraphics

final class ShortcutTests: XCTestCase {
    func testDisplayStringOrder() {
        let s = Shortcut(keyCode: 1, modifiers: CGEventFlags([.maskCommand, .maskShift, .maskControl, .maskAlternate]).rawValue, keyLabel: "S")
        XCTAssertEqual(s.displayString, "⌃⌥⇧⌘S")
    }

    func testSingleKeyAndNamedKeys() {
        XCTAssertEqual(Shortcut(keyCode: 11, modifiers: 0, keyLabel: Shortcut.label(keyCode: 11, characters: "b")).displayString, "B")
        XCTAssertEqual(Shortcut.label(keyCode: 49, characters: " "), "Space")
        XCTAssertEqual(Shortcut.label(keyCode: 96, characters: "\u{F708}"), "F5")
        XCTAssertEqual(Shortcut.label(keyCode: 200, characters: nil), "Key 200")
    }

    func testNonModifierBitsAreDropped() {
        let caps = CGEventFlags.maskAlphaShift.rawValue
        let s = Shortcut(keyCode: 1, modifiers: caps | CGEventFlags.maskCommand.rawValue, keyLabel: "S")
        XCTAssertEqual(s.flags, .maskCommand)
    }

    func testCodableRoundTrip() throws {
        let s = Shortcut(keyCode: 35, modifiers: CGEventFlags.maskAlternate.rawValue, keyLabel: "P")
        XCTAssertEqual(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(s)), s)
    }
}
