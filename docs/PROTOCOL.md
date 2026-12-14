# A210C screensaver protocol

Source: static reading of the official AnkerDockManager 1.1.7 app, cross-checked against
the responses in its own log. The upload sequence below works on a real A210C (2026-12-14).

## Device

| Function | VID:PID | USB class |
|---|---|---|
| Control channel | `291a:010c` | CDC ACM, `/dev/cu.usbmodem*`, 115200 8N1 |
| Billboard | `291a:210c` | not used |
| Hub | `2109:0822` | VIA Labs |

No outer framing: each command is written as raw bytes. Requests start `02 <cmd>`,
replies start `0A <cmd>`. Integers are big-endian.

**The same channel carries firmware updates** (for example `02 00 …`, `02 65 …`, `02 A3`).
A sender must only allow the opcodes below.

## Image

Baseline JPEG, 320 × 240, at most 65520 bytes. The checksum is CRC-16/CCITT-FALSE
(poly `0x1021`, init `0xFFFF`) over the JPEG file; it also serves as the image's ID.

## Upload

### 1. Announce: `02 20` (32 bytes)

```
02 20
a1 01 ff
a2 05 03 <u32 jpeg size>
a3 02 01 <u8 = 00>
a4 03 02 <u16 = 0037>          chunk size 55
a5 05 03 <u32 chunk count>
a6 02    <u16 crc16>
```

Reply `0a 20 <status>`: `00` go, `01` busy (retry), anything else abort.

### 2. Data: `02 21 <u32 seq from 0> <up to 55 bytes>`, one per chunk

Final reply after the last chunk: `0a 21 <status> …`: `10` stored, `11` failed.

### 3. Show it: `02 19 <u16 crc16>` (no reply)

### 4. Enable the custom screensaver: `02 1f 01` (no reply)

The official app switches it off when the last image is deleted.

## Hardware button

Pressing the button switches from the custom screensaver back to the normal view.
On a real A210C no unsolicited bytes arrived and the replies to `02 16`, `02 17`, `02 18`,
`02 1c`, `02 27`, `02 2b` and `02 38 02` did not change (2026-12-14), so no way to detect
a press from the Mac is known.

## Slots

The hub keeps up to 8 images and can rotate through them.

| Request | Meaning | Reply |
|---|---|---|
| `02 1c` | carousel state | `0a 1c <on> <count> <slot> <bitmap> <u16 seconds>` |
| `02 1a <u16 crc16>` | delete that image | `0a 1a …` |

Uploads are persisted on the device, so limit the update rate.
