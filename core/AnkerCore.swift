// Shared by the CLI and the menu bar app: protocol, serial port, rendering, sending.
// Protocol: docs/PROTOCOL.md
import CoreGraphics
import CoreText
import CryptoKit
import Foundation
import IOKit
import IOKit.serial
import ImageIO

let width = 320, height = 240, maxJPEG = 65520, chunk = 55
let minInterval: TimeInterval = 5
let maxSlots = 8
let apiPort: UInt16 = 47821

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

// MARK: - Protocol

func crc16(_ d: Data) -> UInt16 {
    var c: UInt16 = 0xFFFF
    for b in d {
        c ^= UInt16(b) << 8
        for _ in 0..<8 { c = c & 0x8000 != 0 ? (c << 1) ^ 0x1021 : c << 1 }
    }
    return c
}

func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
func be32(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8((v >> $0) & 0xFF) } }

func announce(size: Int, crc: UInt16) -> [UInt8] {
    var f: [UInt8] = [0x02, 0x20, 0xA1, 0x01, 0xFF, 0xA2, 0x05, 0x03] + be32(size)
    f += [0xA3, 0x02, 0x01, 0x00, 0xA4, 0x03, 0x02] + be16(UInt16(chunk))
    f += [0xA5, 0x05, 0x03] + be32((size + chunk - 1) / chunk)
    return f + [0xA6, 0x02] + be16(crc)
}

func dataFrames(_ jpeg: Data) -> [[UInt8]] {
    stride(from: 0, to: jpeg.count, by: chunk).enumerated().map { seq, start in
        [0x02, 0x21] + be32(seq) + [UInt8](jpeg.dropFirst(start).prefix(chunk))
    }
}

/// Safety gate: the channel also carries firmware updates, so nothing else may leave.
/// "custom screensaver on"; without it an uploaded image stays invisible.
let showCustom: [UInt8] = [0x02, 0x1F, 0x01]
let allowedOpcodes: Set<UInt8> = [0x19, 0x1A, 0x1C, 0x20, 0x21]
func isAllowed(_ f: [UInt8]) -> Bool {
    f == showCustom || (f.count >= 2 && f[0] == 0x02 && allowedOpcodes.contains(f[1]))
}

// MARK: - Serial port

/// The callout device of USB 291a:010c, and only that one.
func findPort() -> String? {
    var it: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &it)
    defer { IOObjectRelease(it) }
    while case let s = IOIteratorNext(it), s != 0 {
        defer { IOObjectRelease(s) }
        func search(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(s, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        if search("idVendor") as? Int == 0x291A, search("idProduct") as? Int == 0x010C {
            return search(kIOCalloutDeviceKey) as? String
        }
    }
    return nil
}

final class Port {
    private let fd: Int32
    private var buffer: [UInt8] = []

    init(_ path: String) throws {
        fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { throw Failure("cannot open \(path) (is AnkerDockManager still running?)") }
        _ = ioctl(fd, TIOCEXCL)
        var t = termios()
        tcgetattr(fd, &t)
        cfmakeraw(&t)
        cfsetspeed(&t, speed_t(B115200))
        t.c_cflag |= tcflag_t(CLOCAL | CREAD)
        tcsetattr(fd, TCSANOW, &t)
        tcflush(fd, TCIOFLUSH)
    }
    deinit { close(fd) }

    func send(_ frame: [UInt8]) throws {
        guard isAllowed(frame) else { throw Failure("refusing to send non-whitelisted frame") }
        var off = 0
        let deadline = Date() + 5
        while off < frame.count {
            let n = frame.withUnsafeBytes { write(fd, $0.baseAddress! + off, frame.count - off) }
            if n > 0 { off += n }
            else if errno != EAGAIN || Date() > deadline { throw Failure("serial write failed") }
            else { usleep(1000) }
        }
        tcdrain(fd)
    }

    /// Waits for `0a <cmd>` followed by at least `length - 2` bytes.
    func reply(_ cmd: UInt8, length: Int, timeout: TimeInterval) -> [UInt8]? {
        let deadline = Date() + timeout
        var tmp = [UInt8](repeating: 0, count: 512)
        repeat {
            let n = read(fd, &tmp, tmp.count)
            if n > 0 { buffer += tmp[0..<n] }
            if buffer.count >= length,
               let i = (0...(buffer.count - length)).first(where: { buffer[$0] == 0x0A && buffer[$0 + 1] == cmd }) {
                let r = Array(buffer[i..<(i + length)])
                buffer.removeFirst(i + length)
                return r
            }
            if n <= 0 { usleep(2000) }
        } while Date() < deadline
        return nil
    }
}

func slotCount(_ port: Port) throws -> (count: Int, raw: [UInt8]) {
    try port.send([0x02, 0x1C])
    guard let r = port.reply(0x1C, length: 8, timeout: 3) else { throw Failure("hub did not answer 02 1c") }
    return (Int(r[3]), r)
}

func upload(_ jpeg: Data, _ port: Port) throws {
    let crc = crc16(jpeg)
    var go = false
    for _ in 0..<3 where !go {
        try port.send(announce(size: jpeg.count, crc: crc))
        let r = port.reply(0x20, length: 3, timeout: 20)
        if r?[2] == 0 { go = true }
        else if let r, r[2] != 1 { throw Failure("hub rejected the image, status \(r[2])") }
        else { usleep(400_000) }
    }
    guard go else { throw Failure("hub busy or silent") }
    for f in dataFrames(jpeg) { try port.send(f) }
    let r = port.reply(0x21, length: 3, timeout: 90)
    guard r?[2] == 0x10 else { throw Failure("upload not confirmed, status \(r.map { "\($0[2])" } ?? "timeout")") }
    try port.send([0x02, 0x19] + be16(crc))
    try port.send(showCustom)
}

// MARK: - Rendering

/// `rows` (a list) replaces `text`; each row is one line, cut off with an ellipsis.
func render(title: String, text: String, progress: Double?, accent: String, textSize: Double = 34,
            rows: [String] = [], background: String = "111111", textColor: String = "FFFFFF") throws -> Data {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func color(_ hex: String) -> CGColor {
        let v = UInt32(hex, radix: 16) ?? 0xD97757
        return CGColor(srgbRed: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255,
                       blue: Double(v & 255) / 255, alpha: 1)
    }
    func fill(_ r: CGRect, _ c: CGColor) { ctx.setFillColor(c); ctx.fill(r) }
    func draw(_ s: String, size: Double, color c: CGColor, rect: CGRect) {
        var size = size
        while true {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
            let attr = NSAttributedString(string: s, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): c,
            ])
            let setter = CTFramesetterCreateWithAttributedString(attr)
            var fit = CFRange()
            _ = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, rect.size, &fit)
            if fit.length < attr.length && size > 18 { size -= 2; continue }
            CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: rect, transform: nil), nil), ctx)
            return
        }
    }
    fill(CGRect(x: 0, y: 0, width: width, height: height), color(background))
    fill(CGRect(x: 0, y: height - 8, width: width, height: 8), color(accent))
    draw(title, size: 22, color: color(accent), rect: CGRect(x: 18, y: 180, width: 284, height: 34))
    if rows.isEmpty {
        draw(text, size: textSize, color: color(textColor), rect: CGRect(x: 18, y: 52, width: 284, height: 118))
    } else {
        let font = CTFontCreateUIFontForLanguage(.system, 22, nil)!
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(textColor),
        ]
        let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        for (i, row) in rows.prefix(5).enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: row, attributes: attributes))
            ctx.textPosition = CGPoint(x: 18, y: 150 - Double(i) * 29)
            CTLineDraw(CTLineCreateTruncatedLine(line, 284, .end, ellipsis) ?? line, ctx)
        }
    }
    if let progress {
        fill(CGRect(x: 18, y: 22, width: 284, height: 14), color("333333"))
        fill(CGRect(x: 18, y: 22, width: 284 * min(max(progress, 0), 1), height: 14), color(accent))
    }
    let image = ctx.makeImage()!
    for quality in [0.9, 0.7, 0.5, 0.3] {
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Failure("JPEG encoding failed") }
        if out.length <= maxJPEG { return out as Data }
    }
    throw Failure("image too large")
}

// MARK: - State (hash check, rate limit, our own slot)

struct State: Codable {
    var sha = ""
    var crc: UInt16?
    var sentAt = Date.distantPast
    var day: String?
    var writes: Int?
}

let defaultDailyLimit = 1000
func today() -> String { String(ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])) }
func writesToday() -> Int {
    let state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: stateFile)))
    return state?.day == today() ? state?.writes ?? 0 : 0
}

/// Deletes the image this tool uploaded (never any other) and forgets the state.
func removeOwnImage(portPath: String) throws {
    if let state = try? JSONDecoder().decode(State.self, from: Data(contentsOf: stateFile)), let crc = state.crc {
        let port = try Port(portPath)
        try port.send([0x02, 0x1A] + be16(crc))
        _ = port.reply(0x1A, length: 3, timeout: 3)
    }
    try? FileManager.default.removeItem(at: stateDir)
}

let stateDir = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: ProcessInfo.processInfo.environment["ANKER_STATE_DIR"] ?? "Library/Application Support/AnkerHubDisplay")
let stateFile = stateDir.appending(path: "state.json")

func send(_ jpeg: Data, portPath: String, force: Bool = false, dailyLimit: Int = defaultDailyLimit) throws {
    try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
    // One sender at a time (hooks fire in parallel); of the waiting ones only the newest sends.
    let latest = stateDir.appending(path: "latest"), ticket = UUID().uuidString
    try ticket.write(to: latest, atomically: true, encoding: .utf8)
    let lock = open(stateDir.appending(path: "lock").path, O_CREAT | O_RDWR, 0o644)
    defer { close(lock) }
    guard flock(lock, LOCK_EX) == 0 else { throw Failure("cannot lock state") }
    guard (try? String(contentsOf: latest, encoding: .utf8)) == ticket else { return print("skipped: a newer update is waiting") }

    var state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: stateFile))) ?? State()
    let sha = SHA256.hash(data: jpeg).map { String(format: "%02x", $0) }.joined()
    if state.day != today() { state.day = today(); state.writes = 0 }
    let wait = minInterval - Date().timeIntervalSince(state.sentAt)
    if wait > 0 { Thread.sleep(forTimeInterval: wait) }

    let port = try Port(portPath)
    var slots = try slotCount(port).count
    // Skip only while the hub still has images: they may have been deleted in the official app.
    if sha == state.sha && slots > 0 && !force { return print("skipped: image unchanged") }
    guard (state.writes ?? 0) < dailyLimit else { throw Failure("daily limit of \(dailyLimit) uploads reached (protects the hub's storage)") }
    state.sentAt = Date()
    try JSONEncoder().encode(state).write(to: stateFile) // failed attempts count against the rate limit too
    // Only ever delete the image we uploaded ourselves, never the user's.
    if slots >= maxSlots, let old = state.crc {
        try port.send([0x02, 0x1A] + be16(old))
        _ = port.reply(0x1A, length: 3, timeout: 3)
        state.crc = nil
        state.sha = "" // our image is gone, so never skip the next one as "unchanged"
        try JSONEncoder().encode(state).write(to: stateFile)
        slots = try slotCount(port).count
    }
    guard slots < maxSlots else {
        throw Failure("all \(maxSlots) image slots are used. Free one in AnkerDockManager; nothing was changed.")
    }
    try upload(jpeg, port)
    if let old = state.crc, old != crc16(jpeg) {
        try port.send([0x02, 0x1A] + be16(old))
        _ = port.reply(0x1A, length: 3, timeout: 3)
    }
    state.sha = sha
    state.crc = crc16(jpeg)
    state.sentAt = Date()
    state.writes = (state.writes ?? 0) + 1
    try JSONEncoder().encode(state).write(to: stateFile)
    print("sent \(jpeg.count) bytes")
}

