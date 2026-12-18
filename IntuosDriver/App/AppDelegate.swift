import AppKit
import ApplicationServices
import ServiceManagement

/// Menu bar app: owns the tablet connection and the event poster, shows status and settings.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let tablet = TabletDevice()
    private let poster = EventPoster()
    private let settings = Settings.shared
    private var statusItem: NSStatusItem!
    private var trusted = false
    private let recorder = ShortcutRecorder()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu(); menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        let axTimer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            let t = AXIsProcessTrusted()
            if t != self.trusted { self.trusted = t; self.updateIcon() }
        }
        RunLoop.main.add(axTimer, forMode: .common)

        tablet.onPenReport = { [weak self] bytes in
            guard let self, self.trusted else { return }
            self.poster.handlePen(WacomProtocol.parsePen(bytes))
        }
        tablet.onPadReport = { [weak self] bytes in
            guard let self, self.trusted, let b = WacomProtocol.parsePadButtons(bytes) else { return }
            self.poster.handlePad(buttons: b)
        }
        tablet.onConnectionChange = { [weak self] _ in self?.updateIcon() }
        tablet.start()

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.tablet.reapplyMode() }
        }
    }

    private func updateIcon() {
        let name = !trusted ? "exclamationmark.triangle" : (tablet.isConnected ? "pencil.tip" : "pencil.slash")
        statusItem.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Intuos Driver")
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: tablet.isConnected ? "Intuos CTH-690 connected" : "Tablet not connected", action: nil, keyEquivalent: "")
        if !trusted {
            menu.addItem(item("Grant Accessibility access…", #selector(openAccessibility)))
        }
        menu.addItem(.separator())

        let display = NSMenuItem(title: "Map to display", action: nil, keyEquivalent: "")
        let dm = NSMenu()
        dm.addItem(item("All displays", #selector(pickDisplay(_:)), tag: 0, on: settings.displayID == 0))
        for screen in NSScreen.screens {
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            dm.addItem(item(screen.localizedName, #selector(pickDisplay(_:)), tag: Int(id), on: settings.displayID == id))
        }
        display.submenu = dm; menu.addItem(display)
        menu.addItem(item("Keep display proportions", #selector(toggleAspect), on: settings.keepAspect))

        let curve = NSMenuItem(title: "Pressure feel", action: nil, keyEquivalent: "")
        let cm = NSMenu()
        for (title, v) in [("Soft", 0.6), ("Normal", 1.0), ("Firm", 1.6)] {
            cm.addItem(item(title, #selector(pickCurve(_:)), tag: Int(v * 10), on: abs(settings.pressureCurve - v) < 0.01))
        }
        curve.submenu = cm; menu.addItem(curve)

        menu.addItem(.separator())
        for i in 0..<Settings.buttonKeys.count {
            let b = NSMenuItem(title: "\(Settings.buttonTitles[i]): \(settings.actionTitle(i))", action: nil, keyEquivalent: "")
            let sm = NSMenu()
            for (j, a) in ButtonAction.allCases.enumerated() where a != .custom {
                sm.addItem(item(a.title, #selector(pickAction(_:)), tag: i * 100 + j, on: settings.action(i) == a))
            }
            sm.addItem(.separator())
            if let sc = settings.shortcut(i) {
                let j = ButtonAction.allCases.firstIndex(of: .custom)!
                sm.addItem(item("Shortcut \(sc.displayString)", #selector(pickAction(_:)), tag: i * 100 + j, on: settings.action(i) == .custom))
            }
            sm.addItem(item("Record shortcut…", #selector(recordShortcut(_:)), tag: i))
            b.submenu = sm; menu.addItem(b)
        }
        menu.addItem(.separator())
        let login = item("Start at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(login)
        menu.addItem(item("Quit Intuos Driver", #selector(quit)))
    }

    private func item(_ title: String, _ sel: Selector, tag: Int = 0, on: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self; i.tag = tag; i.state = on ? .on : .off
        return i
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func pickDisplay(_ s: NSMenuItem) { settings.displayID = CGDirectDisplayID(s.tag) }
    @objc private func toggleAspect() { settings.keepAspect.toggle() }
    @objc private func pickCurve(_ s: NSMenuItem) { settings.pressureCurve = Double(s.tag) / 10 }
    @objc private func pickAction(_ s: NSMenuItem) { settings.setAction(ButtonAction.allCases[s.tag % 100], s.tag / 100) }
    @objc private func recordShortcut(_ s: NSMenuItem) {
        let index = s.tag
        recorder.record(for: Settings.buttonTitles[index]) { [weak self] shortcut in
            if let shortcut { self?.settings.setShortcut(shortcut, index) }
        }
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSLog("IntuosDriver: login item: \(error)") }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
