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

## The app

A menu bar item plus a full window (**App öffnen**). The user interface is German.

- **Widgets:** Claude Code status, to-dos, clock, system (CPU, RAM, network),
  pomodoro, FPS, custom text or emoji. Each has its own color; background and text
  color are adjustable, and widgets can rotate automatically.
- **To-dos:** your own entries, today's calendar events and due reminders (Apple
  Calendar and Reminders, including accounts synced into macOS). Ticking off a
  reminder also completes it in Reminders. After the Mac wakes, the list is shown
  for a few minutes.
- **[Personal Dashboard](https://github.com/laith2727/personal-dashboard):** if its
  Mac app is installed, upcoming appointments, tasks, project deadlines, planned content
  and open invoices appear in the menu bar, the window and on the hub, with no setup.
  Appointments also come from the macOS calendar, which covers Google Calendar once the
  Google account is added under System Settings → Internet Accounts.
  Otherwise choose an unencrypted data file or backup. Read only.
- **Overview for when you leave:** the hub cannot update itself, it only shows what the Mac sends.
  When the Mac locks or goes to sleep (lid closed) the app first parks a card with appointments,
  to-dos and the weather, stamped "Stand 15:42", on the hub, so it is still useful after you unplug.
  Live widgets (clock, FPS, system) would stand still at an old value. Unlocking or plugging in
  again brings the normal widget back at once. Switch it off in Settings.
- **Weather:** enter a place in the Widgets page. Data comes from open-meteo.com without an
  account; only the place name is sent, and nothing at all while the field is empty.
- **Keyboard shortcuts:** ⌃⌥⌘K show what is coming up, ⌃⌥⌘N next widget, ⌃⌥⌘T show to-dos, ⌃⌥⌘D tick off the
  top to-do, ⌃⌥⌘P start or stop the pomodoro. The hub's own button is not visible
  to the Mac (see [docs/PROTOCOL.md](docs/PROTOCOL.md)).
- **Protecting the hub:** unchanged images are skipped, at least 5 s between
  uploads, a daily upload limit, and growing pauses after errors.
- The FPS widget shows how often the main screen changes per second (not a game's
  internal frame rate) and needs the Screen Recording permission.

While the app runs, `anker-display send` hands cards to it. You can also call the
API directly (127.0.0.1 only):

```bash
curl -H 'Content-Type: application/json' http://127.0.0.1:47821/push \
  -d '{"title":"Export","text":"FFmpeg","progress":0.4,"seconds":30}'
curl -H 'Content-Type: application/json' http://127.0.0.1:47821/todo -d '{"title":"Milch kaufen"}'
```

Permissions (calendar, reminders, screen recording) survive rebuilds: `build.sh` signs with a
private identity that `macOS-App/signing.sh` creates once in its own keychain
(`~/Library/Keychains/AnkerHubDisplay-signing.keychain-db`, your login keychain is not touched).
If that fails the app is signed ad-hoc and macOS asks for the permissions again after every build.

## Uninstall

`./uninstall.sh`, or **Einstellungen → Alles zurücksetzen** in the app.

## Tests

`macOS-App/test.sh`, `core/.build/anker-display self-test`, `python3 core/fake-hub.test.py`
(run `core/build.sh` first). None of them needs a hub.

## Safety rules

- No fuzzing of the USB interface.
- Only send frames verified from a normal image upload. Never touch firmware update commands.
- At most one update every 3 to 5 seconds, and only if the image's SHA-256 changed,
  to spare the hub's internal flash.

## License

MIT
