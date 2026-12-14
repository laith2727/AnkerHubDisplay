// anker-display command line. Build: core/build.sh
import Foundation

// MARK: - CLI

func selfTest() {
    precondition(crc16(Data("123456789".utf8)) == 0x29B1)
    let h = announce(size: 31411, crc: 0xBD3B)
    precondition(h.count == 32 && h.suffix(2) == [0xBD, 0x3B] && h[8..<12] == [0, 0, 0x7A, 0xB3])
    let d = Data((0..<31411).map { UInt8($0 % 251) })
    let f = dataFrames(d)
    precondition(f.count == 572 && f.last!.count == 6 + 6) // matches the official app's log
    precondition(Data(f.flatMap { $0.dropFirst(6) }) == d && f.allSatisfy(isAllowed))
    for bad: [UInt8] in [[2, 0, 0, 0, 0], [2, 0x65], [2, 0xA3], [3, 0x65], [2, 0x1F, 0]] { precondition(!isAllowed(bad)) }
    print("self-test ok")
}

func pushToApp(_ body: [String: Any]) -> Bool {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(apiPort)/push")!, timeoutInterval: 1)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    let done = DispatchSemaphore(value: 0)
    var ok = false
    URLSession.shared.dataTask(with: request) { _, response, _ in
        ok = (response as? HTTPURLResponse)?.statusCode == 200
        done.signal()
    }.resume()
    done.wait()
    return ok
}

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    defer { args.removeSubrange(i...(i + 1)) }
    return args[i + 1]
}

do {
    let progress = option("--progress").flatMap(Double.init)
    let accent = option("--color") ?? "D97757"
    let out = option("-o")
    let seconds = option("--seconds").flatMap(Double.init)
    let portOverride = ProcessInfo.processInfo.environment["ANKER_PORT"] // tests only
    let command = args.first ?? ""
    switch command {
    case "reset":
        guard let path = portOverride ?? findPort() else { throw Failure("hub display not found (USB 291a:010c)") }
        try removeOwnImage(portPath: path)
        print("removed our image and state")
    case "self-test":
        selfTest()
    case "status", "render", "send":
        guard command == "status" || args.count == 3 else { throw Failure("need <title> <text>") }
        var jpeg = Data()
        if command != "status" {
            jpeg = try render(title: args[1], text: args[2], progress: progress, accent: accent)
            if let out { try jpeg.write(to: URL(fileURLWithPath: out)) }
        }
        if command == "render" { break }
        // A running menu bar app owns the display, so hand the card to it.
        if command == "send", portOverride == nil {
            var body: [String: Any] = ["title": args[1], "text": args[2], "color": accent]
            if let progress { body["progress"] = progress }
            if let seconds { body["seconds"] = seconds }
            if pushToApp(body) { print("handed to the menu bar app"); break }
        }
        guard let path = portOverride ?? findPort() else { throw Failure("hub display not found (USB 291a:010c)") }
        if command == "send" {
            try send(jpeg, portPath: path)
        } else {
            let r = try slotCount(Port(path)).raw
            print("port \(path), images \(r[3])/\(maxSlots), carousel \(r[2] == 0 ? "off" : "on")")
        }
    default:
        print("""
        usage: anker-display send <title> <text> [--progress 0..1] [--color RRGGBB] [--seconds n]
               anker-display render <title> <text> -o preview.jpg
               anker-display status | reset | self-test
        """)
    }
} catch {
    FileHandle.standardError.write(Data("anker-display: \(error)\n".utf8))
    exit(1)
}
