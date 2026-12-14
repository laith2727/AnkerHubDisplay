import Foundation

@main enum Tests {
    static func main() throws {
        let own = { (t: String, done: Bool) in Todo(id: t, title: t, done: done, time: nil, source: .own) }
        precondition(todoRows([own("b", true), own("a", false)]) == ["☐ a", "☑︎ b"]) // open first
        let many = todoRows((1...8).map { own("\($0)", false) })
        precondition(many.count == 5 && many.last == "+ 4 weitere", "\(many)")

        var s = Settings()
        s.rotation = [.clock, .system]
        precondition(s.next(after: .clock) == .system && s.next(after: .system) == .clock && s.next(after: .fps) == .clock)
        let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"interval":300,"unknown":1}"#.utf8))
        precondition(old.interval == 300 && old.dailyLimit == defaultDailyLimit && old.rotation == Settings().rotation)

        // a very long row must still render
        let jpeg = try render(title: "To-dos", text: "", progress: nil, accent: "7FB069",
                              rows: [String(repeating: "lang ", count: 80)])
        precondition(jpeg.count > 1000 && jpeg.count <= maxJPEG)

        precondition(Request(Data("GET /status HTTP/1.1\r\nHost: x\r\n\r\n".utf8))?.path == "/status")
        precondition(Request(Data("POST /push HTTP/1.1\r\nContent-Length: 9\r\n\r\n{}".utf8)) == nil) // incomplete
        print("app tests ok")
    }
}
