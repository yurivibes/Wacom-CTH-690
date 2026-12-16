import Foundation
import CoreGraphics

/// What a side button or ExpressKey does.
enum ButtonAction: String, CaseIterable {
    case none, leftClick, rightClick, middleClick
    case undo, redo, zoomIn, zoomOut, modifierShift, modifierOption, modifierCommand, modifierControl
    /// A key combination the user recorded; stored separately per button (see Settings.shortcut).
    case custom

    var title: String {
        switch self {
        case .none: return "Nothing"
        case .leftClick: return "Click"
        case .rightClick: return "Right click"
        case .middleClick: return "Middle click"
        case .undo: return "Undo (⌘Z)"
        case .redo: return "Redo (⇧⌘Z)"
        case .zoomIn: return "Zoom in (⌘+)"
        case .zoomOut: return "Zoom out (⌘−)"
        case .modifierShift: return "Hold ⇧ Shift"
        case .modifierOption: return "Hold ⌥ Option"
        case .modifierCommand: return "Hold ⌘ Command"
        case .modifierControl: return "Hold ⌃ Control"
        case .custom: return "Shortcut"
        }
    }
}

/// User settings, stored in UserDefaults.
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    /// Display the tablet maps to; 0 = all displays together.
    var displayID: CGDirectDisplayID {
        get { CGDirectDisplayID(d.integer(forKey: "displayID")) }
        set { d.set(Int(newValue), forKey: "displayID") }
    }
    /// Keep the display's aspect ratio by using only part of the tablet.
    var keepAspect: Bool {
        get { d.object(forKey: "keepAspect") as? Bool ?? false }
        set { d.set(newValue, forKey: "keepAspect") }
    }
    /// Raw pressure (0...2047) above which the pen tip counts as touching.
    var tipThreshold: Int {
        get { d.object(forKey: "tipThreshold") as? Int ?? 10 }
        set { d.set(newValue, forKey: "tipThreshold") }
    }
    /// Pressure curve exponent: 1 = linear, <1 softer, >1 firmer.
    var pressureCurve: Double {
        get { d.object(forKey: "pressureCurve") as? Double ?? 1.0 }
        set { d.set(newValue, forKey: "pressureCurve") }
    }

    static let buttonKeys = ["lowerButton", "upperButton", "expressKey1", "expressKey2", "expressKey3", "expressKey4"]
    static let buttonTitles = ["Pen lower button", "Pen upper button", "ExpressKey 1", "ExpressKey 2", "ExpressKey 3", "ExpressKey 4"]
    private static let buttonDefaults: [ButtonAction] = [.rightClick, .middleClick, .undo, .redo, .zoomOut, .zoomIn]

    func action(_ index: Int) -> ButtonAction {
        d.string(forKey: Self.buttonKeys[index]).flatMap(ButtonAction.init(rawValue:)) ?? Self.buttonDefaults[index]
    }
    func setAction(_ a: ButtonAction, _ index: Int) { d.set(a.rawValue, forKey: Self.buttonKeys[index]) }

    /// The recorded shortcut for a button (used when its action is .custom).
    func shortcut(_ index: Int) -> Shortcut? {
        d.data(forKey: Self.buttonKeys[index] + ".shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }
    func setShortcut(_ s: Shortcut, _ index: Int) {
        d.set(try? JSONEncoder().encode(s), forKey: Self.buttonKeys[index] + ".shortcut")
        setAction(.custom, index)
    }

    /// Menu text for a button's current setting, e.g. "Undo (⌘Z)" or "⇧⌘S".
    func actionTitle(_ index: Int) -> String {
        let a = action(index)
        if a == .custom { return shortcut(index)?.displayString ?? "Shortcut (not recorded)" }
        return a.title
    }
}
