import AppKit
import CoreGraphics

/// Turns decoded tablet reports into macOS tablet + mouse events, so apps get position, pressure and the eraser.
final class EventPoster {
    private let settings = Settings.shared
    private let source = CGEventSource(stateID: .hidSystemState)
    private let deviceID: Int64 = 0x0C69   // arbitrary, must match between proximity and pointer events
    private var inProximity = false
    private var isEraser = false
    private var toolID = 0
    private var serial = 0
    private var tipDown = false
    private var lower = false, upper = false
    private var lastPoint = CGPoint.zero
    private var padState: UInt8 = 0
    private var heldModifiers: CGEventFlags = []

    // MARK: pen

    func handlePen(_ report: WacomProtocol.PenReport) {
        switch report {
        case let .enterProximity(id, s, eraser):
            toolID = id; serial = s; isEraser = eraser
            postProximity(enter: true)
        case .inRange:
            if tipDown { setTip(false, pressure: 0) }
        case .leaveProximity:
            if tipDown { setTip(false, pressure: 0) }
            releaseButtons()
            if inProximity { postProximity(enter: false) }
        case .sample(let s):
            if !inProximity { postProximity(enter: true) }
            lastPoint = map(x: s.x, y: s.y)
            let down = s.pressure > settings.tipThreshold
            let p = normalized(s.pressure)
            if down != tipDown { setTip(down, pressure: p) } else { postMove(pressure: down ? p : 0) }
            setButton(0, pressed: s.lowerButton, state: &lower)
            setButton(1, pressed: s.upperButton, state: &upper)
        case .ignored:
            break
        }
    }

    private func normalized(_ raw: Int) -> Double {
        let t = max(0, raw - settings.tipThreshold)
        let v = Double(t) / Double(WacomProtocol.maxPressure - settings.tipThreshold)
        return pow(min(max(v, 0), 1), settings.pressureCurve)
    }

    /// Tablet coordinates -> global display coordinates (top-left origin).
    private func map(x: Int, y: Int) -> CGPoint {
        var bounds = CGRect.null
        if settings.displayID != 0, CGDisplayIsActive(settings.displayID) != 0 {
            bounds = CGDisplayBounds(settings.displayID)
        } else {
            var ids = [CGDirectDisplayID](repeating: 0, count: 16); var n: UInt32 = 0
            CGGetActiveDisplayList(16, &ids, &n)
            for i in 0..<Int(n) { bounds = bounds.union(CGDisplayBounds(ids[i])) }
        }
        var tx = Double(x) / Double(WacomProtocol.maxX)
        var ty = Double(y) / Double(WacomProtocol.maxY)
        if settings.keepAspect {
            let tabletAspect = Double(WacomProtocol.maxX) / Double(WacomProtocol.maxY)
            let screenAspect = bounds.width / bounds.height
            if screenAspect > tabletAspect { ty = ty * screenAspect / tabletAspect }   // use the top part of the tablet
            else { tx = tx * tabletAspect / screenAspect }                           // use the left part
        }
        tx = min(max(tx, 0), 1); ty = min(max(ty, 0), 1)
        return CGPoint(x: bounds.minX + tx * (bounds.width - 1), y: bounds.minY + ty * (bounds.height - 1))
    }

    private func postProximity(enter: Bool) {
        inProximity = enter
        guard let e = CGEvent(source: source) else { return }
        e.type = .tabletProximity
        e.location = lastPoint
        e.setIntegerValueField(.tabletProximityEventVendorID, value: Int64(WacomProtocol.vendorID))
        e.setIntegerValueField(.tabletProximityEventTabletID, value: 1)
        e.setIntegerValueField(.tabletProximityEventPointerID, value: 1)
        e.setIntegerValueField(.tabletProximityEventDeviceID, value: deviceID)
        e.setIntegerValueField(.tabletProximityEventSystemTabletID, value: 1)
        e.setIntegerValueField(.tabletProximityEventVendorPointerType, value: Int64(toolID))
        e.setIntegerValueField(.tabletProximityEventVendorPointerSerialNumber, value: Int64(serial))
        e.setIntegerValueField(.tabletProximityEventCapabilityMask, value: 0x0587) // x, y, buttons, pressure, device id
        e.setIntegerValueField(.tabletProximityEventPointerType, value: isEraser ? 3 : 1) // NSPointingDeviceType pen/eraser
        e.setIntegerValueField(.tabletProximityEventEnterProximity, value: enter ? 1 : 0)
        e.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletProximity.rawValue))
        e.post(tap: .cghidEventTap)
    }

    private func pointerEvent(_ type: CGEventType, button: CGMouseButton, pressure: Double) -> CGEvent? {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: lastPoint, mouseButton: button) else { return nil }
        e.flags = heldModifiers
        e.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
        e.setDoubleValueField(.mouseEventPressure, value: pressure)
        e.setIntegerValueField(.tabletEventPointX, value: Int64(lastPoint.x))
        e.setIntegerValueField(.tabletEventPointY, value: Int64(lastPoint.y))
        e.setIntegerValueField(.tabletEventPointPressure, value: Int64(pressure * 65535))
        e.setIntegerValueField(.tabletEventDeviceID, value: deviceID)
        e.setIntegerValueField(.tabletEventVendor1, value: Int64(toolID))
        return e
    }

    private func setTip(_ down: Bool, pressure: Double) {
        tipDown = down
        pointerEvent(down ? .leftMouseDown : .leftMouseUp, button: .left, pressure: pressure)?.post(tap: .cghidEventTap)
    }

    private func postMove(pressure: Double) {
        let type: CGEventType = tipDown ? .leftMouseDragged : (lower && settings.action(0) == .rightClick ? .rightMouseDragged : .mouseMoved)
        pointerEvent(type, button: tipDown ? .left : .right, pressure: pressure)?.post(tap: .cghidEventTap)
    }

    // MARK: buttons

    private func setButton(_ index: Int, pressed: Bool, state: inout Bool) {
        guard pressed != state else { return }
        state = pressed
        perform(index, pressed: pressed)
    }

    private func releaseButtons() {
        setButton(0, pressed: false, state: &lower)
        setButton(1, pressed: false, state: &upper)
    }

    func handlePad(buttons: UInt8) {
        let changed = buttons ^ padState
        padState = buttons
        for bit in 0..<4 where changed & (1 << bit) != 0 {
            perform(2 + bit, pressed: buttons & (1 << bit) != 0)
        }
    }

    private func perform(_ index: Int, pressed: Bool) {
        switch settings.action(index) {
        case .none: break
        case .leftClick: click(.left, down: pressed)
        case .rightClick: click(.right, down: pressed)
        case .middleClick: click(.center, down: pressed)
        case .undo: if pressed { key(6, [.maskCommand]) }                 // Z
        case .redo: if pressed { key(6, [.maskCommand, .maskShift]) }
        case .zoomIn: if pressed { key(24, [.maskCommand]) }              // =
        case .zoomOut: if pressed { key(27, [.maskCommand]) }             // -
        case .modifierShift: modifier(.maskShift, keyCode: 56, pressed)
        case .modifierOption: modifier(.maskAlternate, keyCode: 58, pressed)
        case .modifierCommand: modifier(.maskCommand, keyCode: 55, pressed)
        case .modifierControl: modifier(.maskControl, keyCode: 59, pressed)
        case .custom:
            // Key down while the button is held, key up on release, so held keys (Space to pan, B for a
            // temporary brush) behave like the keyboard.
            if let sc = settings.shortcut(index) { keyEvent(sc.keyCode, sc.flags, down: pressed) }
        }
    }

    private func click(_ button: CGMouseButton, down: Bool) {
        let type: CGEventType
        switch button {
        case .left: type = down ? .leftMouseDown : .leftMouseUp
        case .right: type = down ? .rightMouseDown : .rightMouseUp
        default: type = down ? .otherMouseDown : .otherMouseUp
        }
        pointerEvent(type, button: button, pressure: down ? 1 : 0)?.post(tap: .cghidEventTap)
    }

    private func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        keyEvent(code, flags, down: true)
        keyEvent(code, flags, down: false)
    }

    private func keyEvent(_ code: CGKeyCode, _ flags: CGEventFlags, down: Bool) {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        e?.flags = flags.union(heldModifiers)
        e?.post(tap: .cghidEventTap)
    }

    private func modifier(_ flag: CGEventFlags, keyCode: CGKeyCode, _ pressed: Bool) {
        if pressed { heldModifiers.insert(flag) } else { heldModifiers.remove(flag) }
        let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: pressed)
        e?.type = .flagsChanged
        e?.flags = heldModifiers
        e?.post(tap: .cghidEventTap)
    }
}
