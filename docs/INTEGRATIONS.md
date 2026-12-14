# Integrations

## Claude Code

Merge [examples/claude-hooks.json](../examples/claude-hooks.json) into `~/.claude/settings.json`.

## FFmpeg

```bash
examples/ffmpeg-progress.sh input.mov output.mp4 -c:v libx264
```

## Apple Shortcuts

Add the action **Get Contents of URL**:

- URL `http://127.0.0.1:47821/push`
- Method `POST`, request body `JSON`
- Fields `title` and `text` (text), optionally `progress` (number 0 to 1) and `seconds` (number)

Or use **Run Shell Script** with `~/.local/bin/anker-display send "Title" "Text"`.

## Webhooks and other tools

Anything on your Mac can `POST /push` (see the README). The server listens on
127.0.0.1 only, so services on the internet cannot reach it. To receive their
webhooks you would need your own relay or tunnel, and you should authenticate
requests there before forwarding them.
