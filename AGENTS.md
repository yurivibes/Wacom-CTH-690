# AGENTS.md

Guidance for anyone (human or coding agent) changing this repository. Start with [README.md](README.md) for what the
project does and [ARCHITECTURE.md](ARCHITECTURE.md) for how it works.

## Project in one paragraph

A user-space macOS driver for the Wacom Intuos Art M (CTH-690, USB `056a:033e`). A menu bar app (Swift, AppKit,
macOS 13+) opens the tablet's vendor HID interfaces with IOKit, switches it to Wacom mode, decodes pen and ExpressKey
reports (`WacomProtocol`), and posts tablet, mouse and keyboard events with Core Graphics (`EventPoster`). No kernel
or system extension; the only permission is Accessibility.

## Setup

- macOS with Xcode 15 or later. `brew install xcodegen` to regenerate the project.
- The Xcode project is generated: edit `project.yml`, run `xcodegen`, and commit `project.yml` **and**
  `IntuosDriver.xcodeproj` together. Do not hand-edit `project.pbxproj`.
- Files added under `IntuosDriver/` are picked up by the app target automatically after `xcodegen`. Files the test
  target needs must be listed in `project.yml` under `IntuosDriverTests.sources`.

## Build and test

```sh
xcodegen
xcodebuild -scheme IntuosDriver -destination 'platform=macOS' -derivedDataPath build CODE_SIGN_IDENTITY=- build-for-testing
xcrun xctest build/Build/Products/Debug/IntuosDriverTests.xctest
```

- `CODE_SIGN_IDENTITY=-` signs ad hoc so builds work without a team (for example over SSH or in CI).
- On a headless or SSH session `xcodebuild ... test` can hang because the test runner never reports back; use
  `build-for-testing` followed by `xcrun xctest` as above.
- To run the app outside Xcode, build it with `scripts/build-app.sh` (needs a team: `DEVELOPMENT_TEAM=...` or one
  chosen in Xcode). It produces `./IntuosDriver.app` (ignored by git) and fails if the app is not signed by a team.
  Ad hoc builds are fine for tests, but the Accessibility permission does not apply to them, so the driver posts no
  events when started on its own.
- A change is ready when the build has no errors or warnings in this project's Swift files and all tests pass.
- Unit tests cannot cover posting events or the HID connection. For changes to `TabletDevice`, `EventPoster` or the
  app, also test by hand with the tablet: hover, draw with light and hard pressure in a drawing app, both side
  buttons, each ExpressKey, unplug and replug, sleep and wake. Say in the PR what was tested by hand.

## Conventions

- `WacomProtocol.swift` stays pure (Foundation only, no state, no IOKit or AppKit) so it can be compiled into the test
  target. Every protocol rule needs a unit test that uses **bytes recorded from a real tablet**, not invented packets.
- Everything runs on the main run loop. Keep it that way; if you add a background thread, document it in
  ARCHITECTURE.md.
- Do not copy code from Wacom's driver or from the Linux kernel (GPL). Use them, and your own recordings, only for facts
  about the protocol, and say where a fact came from.
- The app must stay non-sandboxed with Hardened Runtime and an empty `DEVELOPMENT_TEAM` in `project.yml`, so every
  user signs with their own team.
- Do not write anything to the tablet except the mode-switch feature report, unless the change is explicitly about that.
- New user settings go in `Settings` with a default value, and appear in the menu.

## Working out the protocol: capture with hidprobe

```sh
swiftc -O Tools/hidprobe.swift -o /tmp/hidprobe
/tmp/hidprobe 40      # listen for 40 seconds
```

Quit IntuosDriver first. During the capture, hover the pen, draw with light then hard pressure, press each side
button, flip to the eraser, press each ExpressKey and touch the surface. Save the output and analyse it with a script:
count the byte-1 values, decode enter, sample and leave packets, and find the minimum and maximum of X, Y and pressure.
Turn representative lines into unit tests.

## Keeping documentation up to date

- Any change to behaviour, menu items, settings, defaults, supported models, permissions, build or test commands
  updates the affected docs (README.md, ARCHITECTURE.md, this file) in the **same** PR. A PR without the doc update
  is incomplete.
- Before opening a PR, re-read the parts of the docs that describe the code you touched and fix anything that no
  longer matches.
- Update this file whenever setup, tests or the workflow change. Do not ask first; include it in the PR.
- The PR description lists the doc files updated, or says why none needed to change.

## Hosting and workflow

- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/): `feat: …`, `fix: …`, `docs: …`,
  `build: …`, `ci: …`, `refactor: …`, `test: …`, `chore: …`; a `!` after the type or a `BREAKING CHANGE:` footer marks
  a breaking change. [semantic-release](https://semantic-release.gitbook.io/) (`.releaserc.json`,
  `.github/workflows/release.yml`) reads the commits that land on `main` and creates the version tag (`vX.Y.Z`) and a
  GitHub release: `feat` → minor, `fix` → patch, breaking → major, other types → no release.
- Merge pull requests with a merge commit or rebase so each conventional commit reaches `main`. When squashing, the
  PR title becomes the commit message, so it must follow the same format.

- Work on a feature branch and open a pull request against `main`. Do not push to `main` directly.
- PR descriptions state what changed, what was tested (unit tests and by hand), and the docs updated.
