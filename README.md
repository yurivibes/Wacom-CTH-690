# Intuos Driver (CTH-690)

A small user-space driver for the **Wacom Intuos Art M (CTH-690, USB 056a:033e)** on macOS 13 and later,
including macOS 27. Wacom stopped supporting this tablet after driver 6.4.10 (macOS 12–15).

It does not modify Wacom's driver, and it has no kernel or system extension. It is a normal menu bar app that:

1. opens the tablet's pen interface (vendor usage page `0xFF0D`) with IOKit HID and writes feature report `02 02`,
   which switches the tablet from mouse emulation to full Wacom mode (absolute position, 2048 pressure levels);
2. decodes the raw pen and ExpressKey reports (`IntuosDriver/Driver/WacomProtocol.swift`);
3. posts macOS **tablet** events (`CGEvent` tablet proximity + tablet-point mouse events with pressure), so drawing
   apps (Photoshop, Krita, Procreate Dreams, Affinity, Pixelmator…) see a pressure-sensitive pen, not a mouse.

## Build, sign, run

1. Open `IntuosDriver.xcodeproj` in Xcode.
2. Target **IntuosDriver → Signing & Capabilities**: pick your Team (Automatic signing). Do the same for
   **IntuosDriverTests** if you run the tests.
3. Product → Run (⌘R). A pencil icon appears in the menu bar.
4. macOS asks for **Accessibility** access (System Settings → Privacy & Security → Accessibility). Turn on
   *IntuosDriver*. This is needed to move the cursor and send clicks. Re-signing with another identity makes macOS
   ask again (the permission is tied to the signature).
5. Optional: menu → *Start at login*.

To regenerate the project after editing `project.yml`: `brew install xcodegen && xcodegen`.

Command line: `xcodebuild -scheme IntuosDriver -destination 'platform=macOS' test` runs the protocol tests;
`xcodebuild -scheme IntuosDriver -configuration Release build` builds the app (add your team with
`DEVELOPMENT_TEAM=XXXXXXXXXX`).

## Menu

- Map to display: all displays or one; *Keep display proportions* uses only the part of the tablet matching the
  display's aspect ratio.
- Pressure feel: Soft / Normal / Firm (pressure curve exponent 0.6 / 1.0 / 1.6).
- Pen buttons and the 4 ExpressKeys: click, right/middle click, undo, redo, zoom, hold a modifier, or
  **Record shortcut…**: press any key combination (e.g. B, Space, ⇧⌘S); Esc cancels. The key is held down for as
  long as the button is, so Space-to-pan style keys work. The last recorded shortcut stays in the submenu.
  Defaults: lower button = right click, upper = middle click, keys 1–4 = undo, redo, zoom out, zoom in.
  ExpressKey numbers follow the report bits (1 = 0x01 … 4 = 0x08); remap if the physical order differs.

## Not supported (yet)

- Finger touch (the CTH model's touch surface).
- Other tablets. `WacomProtocol.productIDs` lists the accepted product IDs. The other 2015 Intuos models
  (CTL-490/CTH-490/CTL-690: 0x033B/0x033C/0x033D) probably use the same pen packets but are untested.

If Wacom's old driver is still installed, uninstall it first, or both will try to drive the tablet.

## Protocol notes

Measured on this tablet (pen LP-190, tool ID 0x8E2), cross-checked with the Linux kernel's `wacom_wac.c`
(feature entry 0x33E, type INTUOSHT2). No code was copied from it.

| Report | Meaning |
|---|---|
| `10 c2 ..` (byte1 & 0xFC = 0xC0) | pen enters proximity; tool ID / serial in bytes 2–8; tool ID bit 3 = eraser |
| `10 20 ..` | in range, no coordinates |
| `10 80 ..` | leaves proximity |
| `10 e0/e1/a0 ..` | sample: X = BE16(b2,b3)<<1 \| b9 bit1, Y = BE16(b4,b5)<<1 \| b9 bit0, pressure = b6<<3 \| (b7&0xC0)>>5 \| b1 bit0; b1 bit1/bit2 = side buttons; range 21600 × 13500, pressure 0–2047 |
| `c0 ..` | status report (ignored) |
| `02 01 80 KK ..` (interface 0xFF00) | ExpressKeys, KK bits 0–3 |
