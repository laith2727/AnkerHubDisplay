# Capturing an image upload

**Never click a firmware update during or around a capture.** If the page asks for one, stop.

1. Quit the AnkerDockManager desktop app (only one program can hold the serial port).
2. Open `https://ankerdockmanager.anker.com` in Chrome, then DevTools (⌥⌘J).
3. Paste the whole of [sniffer.js](sniffer.js) and press Enter (Chrome may first ask you to type `allow pasting`).
4. Double-click the button on the hub, click "Connect device" / "Gerät verbinden", pick the port.
5. Wait 10 s without touching anything (baseline: handshake and polling).
6. `ankerMark("upload red")`, upload `test-images/red.png` as screensaver/theme, wait until done.
7. `ankerMark("upload blue")`, same with `test-images/blue.png`.
8. `ankerMark("upload red again")`, red once more (shows which bytes are counters).
9. `ankerSave()` and attach `anker-dump.txt`.

Dumps can contain your device serial number. They are git-ignored; redact before sharing.
