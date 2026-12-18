# Wacom-CTH-690

A macOS driver for the **Wacom Intuos Art M (model CTH-690, USB `056a:033e`)** that works on macOS 13 and later,
including macOS 27.

Wacom's last driver for this tablet is 6.4.10, which supports macOS 12–15 only. Patching that driver is not an option:
any change breaks Wacom's signature, and macOS only loads an unsigned driver with System Integrity Protection turned off.
This project is a new driver written from scratch. It runs entirely in user space as a small menu bar app, with no
kernel extension, no system extension and no SIP changes. You build and sign it yourself in Xcode.

## Features

- Absolute pen positioning with 2048 pressure levels, delivered as real macOS **tablet events**, so drawing apps
  (Photoshop, Krita, Affinity, Pixelmator, Procreate Dreams, …) see a pressure-sensitive pen, not a mouse.
- Eraser end recognised (for pens that have one).
- Two pen side buttons and four ExpressKeys, each mappable to: click, right click, middle click, undo, redo, zoom in,
  zoom out, hold a modifier, or **any recorded key shortcut** (held for as long as the button is held, so
  Space-to-pan works).
- Map the tablet to all displays or one display, optionally keeping the display's proportions.
- Pressure feel: soft, normal or firm.
- Hot-plug, and re-initialisation after the Mac wakes from sleep.
- Optional start at login.

## Requirements

- macOS 13 or later (tested on macOS 27.2.1, Apple silicon).
- Xcode 15 or later and an Apple ID (a free Personal Team is enough to sign for your own Mac).
- Uninstall Wacom's old driver first if it is installed; otherwise both try to drive the tablet.

## Build, sign and run

1. Open `IntuosDriver.xcodeproj` in Xcode.
2. Select the **IntuosDriver** target → **Signing & Capabilities** and choose your Team (Automatic signing).
   Do the same for **IntuosDriverTests** if you want to run the tests.
3. **Product → Run** (⌘R). A pencil icon appears in the menu bar.
4. When macOS asks, enable **IntuosDriver** in System Settings → Privacy & Security → **Accessibility**. This is
   required to move the pointer and send clicks and keys. The permission is tied to the code signature: if you sign
   again with a different identity, macOS asks again.
5. Optional: menu → **Start at login**.

To keep a standalone copy, build it with the script below (or **Product → Archive → Distribute App → Copy App**) and
move the app to `/Applications`. Don't run the copy in Xcode's DerivedData folder outside Xcode: see
[Standalone build](#standalone-build).

The menu bar icon shows the state: a pencil tip when the tablet is connected, a crossed-out pencil when it is not, and
a warning triangle while Accessibility access is missing.

## Menu

| Item | What it does |
|---|---|
| Map to display | All displays together, or a single display |
| Keep display proportions | Uses only the part of the tablet that matches the display's aspect ratio |
| Pressure feel | Soft / Normal / Firm (pressure curve exponent 0.6 / 1.0 / 1.6) |
| Pen lower / upper button, ExpressKey 1–4 | Choose an action, or **Record shortcut…** and press any key combination (Esc cancels) |
| Start at login | Registers the app as a login item |

Default mapping: lower button = right click, upper button = middle click, ExpressKeys 1–4 = undo, redo, zoom out,
zoom in. ExpressKey numbers follow the bits the tablet reports (1 = `0x01` … 4 = `0x08`).

## Command line

```sh
xcodebuild -scheme IntuosDriver -destination 'platform=macOS' -derivedDataPath build build-for-testing
xcrun xctest build/Build/Products/Debug/IntuosDriverTests.xctest
xcodebuild -scheme IntuosDriver -configuration Release -derivedDataPath build DEVELOPMENT_TEAM=<your team id> build
```

### Standalone build

```sh
DEVELOPMENT_TEAM=<your team id> scripts/build-app.sh          # signed Release build, copied to ./IntuosDriver.app
DEVELOPMENT_TEAM=<your team id> scripts/build-app.sh --run    # same, then quit the running driver and launch it
scripts/build-app.sh --debug                                   # Debug configuration instead of Release
```

`DEVELOPMENT_TEAM` can be left out if you chose a team in Xcode. The script builds into `build/DerivedData`, checks
that the app is signed by a team (not ad hoc) with the bundle ID `dev.local.IntuosDriver`, and copies it to
`./IntuosDriver.app` (ignored by git). Run that copy or move it to `/Applications`.

Why the signature matters: macOS ties the Accessibility permission to it. A build with signing turned off (for example
`CODE_SIGNING_ALLOWED=NO`) or signed ad hoc (`CODE_SIGN_IDENTITY=-`) looks like a different, unapproved app, so
macOS silently drops the events it posts: it works when run from Xcode but does nothing on its own. The script refuses
such a build. After a change of signing identity, remove the old *IntuosDriver* entry under Accessibility (or run
`tccutil reset Accessibility dev.local.IntuosDriver`) and turn it on again.

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After
editing `project.yml`, run `xcodegen` and commit both files.

## Limitations

- Finger touch on the tablet surface is not supported.
- Only the CTH-690 (`0x033E`) has been tested. The other 2015 Intuos models (CTL-490, CTH-490, CTL-690:
  `0x033B`/`0x033C`/`0x033D`) probably use the same pen packets; to try one, add its product ID to
  `WacomProtocol.productIDs`.

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md): how the driver is built, the data flow and the tablet protocol.
- [AGENTS.md](AGENTS.md): working on the code: setup, tests, conventions, and how to capture data from a tablet.

## Disclaimer

Unofficial project, not affiliated with or endorsed by Wacom. "Wacom" and "Intuos" are trademarks of Wacom Co., Ltd.
