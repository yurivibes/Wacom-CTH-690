# Architecture

Wacom-CTH-690 is a user-space driver: a menu bar app that reads the tablet over IOKit HID and turns its reports into
macOS tablet, mouse and keyboard events with Core Graphics. Nothing runs in the kernel and nothing is installed into
the system.

```
 Wacom CTH-690 (USB)
   │  interface 0xFF0D (pen)        interface 0xFF00 (ExpressKeys / touch)
   ▼
 TabletDevice ── IOHIDManager: match, open, mode switch, hot-plug, re-apply after wake
   │  raw report bytes (report ID at byte 0)
   ▼
 WacomProtocol ── pure decoding: PenReport / ExpressKey bit mask
   │
   ▼
 EventPoster ── state machine + CGEvent: tablet proximity, tablet-point mouse events, clicks, keys
   │  reads
   ▼
 Settings (UserDefaults) ◄── AppDelegate menu, ShortcutRecorder
```

## Source layout

| Path | Role |
|---|---|
| `IntuosDriver/App/main.swift` | Starts `NSApplication` as an accessory app (menu bar only, no Dock icon) |
| `IntuosDriver/App/AppDelegate.swift` | Owns `TabletDevice` and `EventPoster`, wires them together, checks the Accessibility permission, builds the menu, handles wake from sleep and the login item |
| `IntuosDriver/App/ShortcutRecorder.swift` | Small floating panel that captures the next key combination for a button |
| `IntuosDriver/Driver/TabletDevice.swift` | IOKit HID: finds the tablet's interfaces, opens them, switches the pen interface to Wacom mode, delivers raw reports |
| `IntuosDriver/Driver/WacomProtocol.swift` | Pure decoder for pen and ExpressKey reports, plus the tablet's constants. No AppKit or IOKit, so it is unit-tested directly |
| `IntuosDriver/Driver/EventPoster.swift` | Turns decoded reports into `CGEvent`s; tracks proximity, tip and button state |
| `IntuosDriver/Driver/Settings.swift` | `ButtonAction` list and all user settings in `UserDefaults` |
| `IntuosDriver/Driver/Shortcut.swift` | A recorded key combination (key code + modifier flags), its menu label and JSON encoding |
| `IntuosDriverTests/` | XCTest unit tests for `WacomProtocol` (on packets recorded from a real tablet) and `Shortcut` |
| `Tools/hidprobe.swift` | Stand-alone command line tool that dumps the tablet's raw reports; used to work out and check the protocol |
| `project.yml` | XcodeGen spec; `IntuosDriver.xcodeproj` is generated from it |

## Components

### TabletDevice (IOKit HID)

- An `IOHIDManager` matches vendor `0x056A`, product IDs from `WacomProtocol.productIDs`, and only the two vendor
  usage pages `0xFF0D` (pen) and `0xFF00` (ExpressKeys/touch). The tablet's third interface, a generic mouse
  (usage page 1, usage 2) used in its default mouse-emulation mode, is deliberately not matched: opening it would need
  the Input Monitoring permission, and it stops sending data once the tablet is in Wacom mode anyway.
- Each matched interface is opened with `IOHIDDeviceOpen` and gets an input report callback with its own buffer.
- On the pen interface it writes **feature report 2 with value 2**, which switches the tablet from mouse emulation to
  Wacom mode (absolute coordinates, full pressure). The tablet falls back to mouse mode after the Mac sleeps, so
  `AppDelegate` calls `reapplyMode()` two seconds after `NSWorkspace.didWakeNotification`.
- Plug and unplug are handled by the manager's matching and removal callbacks; `onConnectionChange` updates the icon.
- Everything is scheduled on the main run loop, so the whole app is single-threaded: no locks are needed.
- The manager is scheduled in the run loop's **common modes**, not only the default mode. While a menu is open
  (including the app's own status menu, clicked with the pen) the main run loop runs in event-tracking mode; with the
  default mode alone the pen reports would stop and the pen could never close the menu. The Accessibility polling
  timer in `AppDelegate` is added to the common modes for the same reason.

### WacomProtocol (decoding)

Turns one report into a value; it keeps no state.

Pen reports (interface `0xFF0D`, report ID `0x10`, 10 bytes):

| Byte 1 pattern | Meaning |
|---|---|
| `& 0xFC == 0xC0` | **Enter proximity.** Tool ID = `b2<<4 \| b3>>4 \| (b7&0x0F)<<16 \| (b8&0xF0)<<8`; serial from bytes 3–7. Tool ID bit 3 set = eraser end |
| `& 0xFE == 0x20` | In range, too far away for coordinates |
| `& 0xFE == 0x80` | Leave proximity |
| otherwise, `(b1>>1)&0x0F <= 3` | **Sample.** X = `BE16(b2,b3)<<1 \| (b9>>1)&1` (0–21600), Y = `BE16(b4,b5)<<1 \| b9&1` (0–13500), pressure = `b6<<3 \| (b7&0xC0)>>5 \| b1&1` (0–2047), lower button = `b1&0x02`, upper button = `b1&0x04`, hover distance = `b9>>2` |

Report ID `0xC0` is a status report and is ignored. ExpressKeys arrive on interface `0xFF00` as report 2:
byte 1 bits 0–2 give the number of 8-byte messages that start at byte 2; a message whose first byte is `0x80` is a
button message, and its next byte holds the four keys in bits 0–3. Other message IDs (2–17) are finger touches and are
currently ignored.

The layout was measured on a real CTH-690 with `Tools/hidprobe.swift` (pen LP-190, tool ID `0x8E2`) and cross-checked
against the public description in the Linux kernel's wacom driver (feature entry `0x33E`, type `INTUOSHT2`). No code
from Wacom or from Linux is used.

### EventPoster (events out)

State: whether the pen is in proximity, eraser or pen, tool ID and serial, tip down, both side buttons, the last
pointer position, the ExpressKey mask, and modifiers currently held by buttons.

- **Proximity.** On enter (or on the first sample if the enter packet was missed) and on leave it posts a
  `tabletProximity` event: vendor ID, tablet/pointer/device IDs, the tool ID and serial, pointer type 1 (pen) or 3
  (eraser), and a capability mask. Drawing apps use this to know a pen, and which end, is present.
- **Position.** Tablet coordinates are scaled to the chosen display's bounds, or to the union of all active displays,
  in global (top-left origin) coordinates. With *Keep display proportions*, only the matching part of the tablet is
  used (the top band or the left band) and values are clamped.
- **Pressure and tip.** The tip counts as down when raw pressure is above `tipThreshold` (default 10). Pressure is
  normalised to 0–1 above the threshold and raised to the pressure-curve exponent. Each sample becomes `leftMouseDown`,
  `leftMouseDragged`, `leftMouseUp` or `mouseMoved`, with subtype `tabletPoint`, `mouseEventPressure` (0–1) and
  `tabletEventPointPressure` (0–65535), the same device ID as the proximity event, and the tool ID.
- **Leaving.** In-range and leave-proximity packets release the tip, and leaving also releases the side buttons, so
  nothing stays stuck if the pen is lifted away.
- **Buttons.** Side buttons and ExpressKeys trigger on changes only. Clicks post mouse down/up at the pen position.
  Presets such as undo send a complete key press on button down. *Hold modifier* posts `flagsChanged` and adds the flag
  to every following event until released. A recorded **shortcut** sends key-down when the button is pressed and
  key-up when it is released, with the recorded modifiers plus any held ones.

All events are posted to `.cghidEventTap`, which requires the Accessibility permission. Until it is granted,
`AppDelegate` drops reports instead of posting, and polls `AXIsProcessTrusted()` every 2 seconds.

### Settings and shortcuts

`Settings.shared` wraps `UserDefaults.standard` (domain = the bundle identifier): `displayID` (0 = all displays),
`keepAspect`, `tipThreshold`, `pressureCurve`, and one action per button under `lowerButton`, `upperButton`,
`expressKey1` … `expressKey4`. A recorded shortcut is stored as JSON under `<button>.shortcut` and the button's action
becomes `custom`. `ShortcutRecorder` shows a floating panel, captures the next `keyDown` with a local event monitor,
and turns `NSEvent` modifiers into `CGEventFlags`. Esc on its own cancels; the `fn` flag is not recorded because arrow
and function keys always carry it.

## Permissions, signing and security

- **Accessibility** is the only permission needed (to post events). Reading the vendor HID interfaces needs no
  permission.
- The app is **not sandboxed**: the App Sandbox does not allow posting synthetic input events. Hardened Runtime is on.
- `DEVELOPMENT_TEAM` is empty in `project.yml`; each user signs with their own team. macOS ties the Accessibility grant
  to the signature.
- The driver only writes the mode-switch feature report to the tablet. It makes no network connections and writes
  nothing to disk except its own preferences.

## Extending

- **Another 2015 Intuos model:** add its product ID to `WacomProtocol.productIDs`, record its reports with `hidprobe`,
  check the ranges (`maxX`, `maxY`, `maxPressure`), and add tests built from the recordings.
- **A new button action:** add a case to `ButtonAction` (with a title) and handle it in `EventPoster.perform`.
- **Finger touch:** decode the touch messages (IDs 2–17) in `WacomProtocol`, then add gesture handling in a separate
  component next to `EventPoster`.
