import AppKit

/// A small window that waits for the next key combination and hands it back. Esc cancels.
final class ShortcutRecorder: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var monitor: Any?
    private var completion: ((Shortcut?) -> Void)?

    func record(for title: String, completion: @escaping (Shortcut?) -> Void) {
        finish(nil)
        self.completion = completion

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 110),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Record shortcut: \(title)"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.delegate = self

        let label = NSTextField(labelWithString: "Press the key combination for \(title).\nEsc cancels.")
        label.alignment = .center
        label.font = .systemFont(ofSize: 14)
        label.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView?.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: panel.contentView!.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: panel.contentView!.centerYAnchor),
        ])
        panel.center()
        self.panel = panel

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = Self.cgFlags(event.modifierFlags)
            if event.keyCode == 53 && mods == 0 { self.finish(nil); return nil }   // Esc alone = cancel
            let shortcut = Shortcut(keyCode: event.keyCode, modifiers: mods,
                                    keyLabel: Shortcut.label(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers))
            self.finish(shortcut)
            return nil   // swallow the key
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { finish(nil) }

    private func finish(_ result: Shortcut?) {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        let done = completion; completion = nil
        if let p = panel { panel = nil; p.delegate = nil; p.close() }
        done?(result)
    }

    static func cgFlags(_ f: NSEvent.ModifierFlags) -> UInt64 {
        var c: CGEventFlags = []
        if f.contains(.command) { c.insert(.maskCommand) }
        if f.contains(.shift) { c.insert(.maskShift) }
        if f.contains(.option) { c.insert(.maskAlternate) }
        if f.contains(.control) { c.insert(.maskControl) }
        // .function is left out: arrow and F keys always carry it, so it would not be a real choice.
        return c.rawValue
    }
}
