import Foundation
import CoreGraphics

/// A recorded key combination, e.g. ⇧⌘S or a single key like B or Space.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    /// Modifier flags in CGEventFlags bits (command, shift, option, control, function).
    var modifiers: UInt64
    /// Key label shown in the menu, without modifier symbols ("S", "Space", "F5").
    var keyLabel: String

    static let modifierMask: UInt64 = CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue
        | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskControl.rawValue | CGEventFlags.maskSecondaryFn.rawValue

    init(keyCode: UInt16, modifiers: UInt64, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.modifierMask
        self.keyLabel = keyLabel
    }

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }

    /// "⌃⌥⇧⌘S", in the order macOS menus use.
    var displayString: String {
        var s = ""
        if flags.contains(.maskSecondaryFn) { s += "fn " }
        if flags.contains(.maskControl) { s += "⌃" }
        if flags.contains(.maskAlternate) { s += "⌥" }
        if flags.contains(.maskShift) { s += "⇧" }
        if flags.contains(.maskCommand) { s += "⌘" }
        return s + keyLabel
    }

    /// Names for keys whose character is not printable. Key codes are the ANSI virtual key codes.
    static func label(keyCode: UInt16, characters: String?) -> String {
        let named: [UInt16: String] = [
            49: "Space", 36: "Return", 76: "Enter", 48: "Tab", 51: "Delete", 117: "Forward Delete", 53: "Esc",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        ]
        if let n = named[keyCode] { return n }
        let c = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return c.isEmpty ? "Key \(keyCode)" : c
    }
}
