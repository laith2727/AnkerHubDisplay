# AnkerHubDisplay

Push your own status cards and notifications to the smart display of the
Anker Nano USB-C Hub (model A210C) from macOS.

**Status: the command line sender works on a real A210C (first upload 2026-12-14).**

Unofficial project, not affiliated with or endorsed by Anker.

## Layout

- `docs/` protocol notes and capture tooling
- `core/` command line sender in Swift, no dependencies
- `macOS-App/` SwiftUI menu bar app with widgets and local HTTP API

## Install

Needs macOS 14 or newer and the Command Line Tools (`xcode-select --install`).

```bash
./install.sh
```

This installs the CLI and the menu bar app and starts the app at login.
Claude Code, FFmpeg, Shortcuts and webhooks: see [docs/INTEGRATIONS.md](docs/INTEGRATIONS.md).

## Use

```bash
anker-display status
anker-display send "Export" "FFmpeg 40 %" --progress 0.4
```

Quit AnkerDockManager first: only one program can use the port. The hub stores at
most 8 images; keep one slot free. The sender only ever deletes its own image.

## Menu bar app

Widgets: Claude Code status, clock, system (CPU, RAM, network), pomodoro, FPS, custom
text or emoji. The FPS widget shows how often the main screen changes per second (not a
game's internal frame rate) and needs the Screen Recording permission.

While the app runs, `anker-display send` hands cards to it. You can also call the
API directly (127.0.0.1 only):

```bash
curl -H 'Content-Type: application/json' http://127.0.0.1:47821/push \
  -d '{"title":"Export","text":"FFmpeg","progress":0.4,"seconds":30}'
```

`seconds` is how long a message stays before the selected widget returns (default 60).
Every changed card is written to the hub's storage, so keep the refresh interval high.

## Safety rules

- No fuzzing of the USB interface.
- Only send frames verified from a normal image upload. Never touch firmware update commands.
- At most one update every 3 to 5 seconds, and only if the image's SHA-256 changed,
  to spare the hub's internal flash.

## License

MIT
