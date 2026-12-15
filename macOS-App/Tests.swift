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
        let sample = #"""
        {"_zugang":[{"wert":"secret"}],
         "kalender":[{"id":"1","titel":"Dreh","typ":"termin","datum_zeit":"2026-12-16T13:00:00.000Z"},
                     {"id":"2","titel":"alt","typ":"termin","datum_zeit":"2026-12-01T13:00:00.000Z"},
                     {"id":"3","titel":"offen","typ":"task","datum_zeit":"2026-12-01T13:00:00.000Z"},
                     {"id":"4","titel":"fertig","typ":"task","erledigt":true,"datum_zeit":"2026-12-15T13:00:00.000Z"},
                     {"id":"5","_geloescht":true}],
         "projekte":[{"id":"p","titel":"Abgabe","status":"aktiv","deadline":"2026-12-20T00:00:00.000"},
                     {"id":"q","titel":"weit weg","status":"aktiv","deadline":"2027-06-01"}],
         "dokumente":[{"id":"r","typ":"rechnung","nummer":"7","status":"bezahlt","faellig_am":"2026-12-15"}]}
        """#
        let now = dashboardDate("2026-12-14T12:00:00", allDay: false)!
        let upcoming = try parseDashboard(Data(sample.utf8), days: 14, now: now)
        precondition(upcoming.map(\.title) == ["offen", "Dreh", "Abgabe"], "\(upcoming.map(\.title))")
        precondition(upcoming[0].when(now: now) == "Überfällig" && upcoming[2].when(now: now).hasSuffix("20.12."))
        precondition((try? parseDashboard(Data(#"{"v":1,"ct":"x"}"#.utf8), days: 14)) == nil) // encrypted sync file
        precondition(mergeUpcoming([upcoming[1]], upcoming).map(\.title) == ["offen", "Dreh", "Abgabe"]) // no duplicate
        let forecast = #"{"current":{"temperature_2m":7.4,"weather_code":2},"daily":{"temperature_2m_max":[9.2],"temperature_2m_min":[2.6],"precipitation_probability_max":[40]}}"#
        let weather = try parseWeather(Data(forecast.utf8), place: "Hannover")
        precondition(weather.line == "\(describeWeather(2).symbol) 7° · 3–9° · 💧40 %", weather.line)
        let place = try parsePlace(Data(#"{"results":[{"name":"Hannover","latitude":52.37,"longitude":9.73}]}"#.utf8))
        precondition(place.name == "Hannover")
        precondition((try? parsePlace(Data("{}".utf8))) == nil && (try? parseWeather(Data("{}".utf8), place: "x")) == nil)
        let away = Model(live: false).awayCard(since: Date())
        let awayJpeg = try away.jpeg()
        precondition(away.title.hasPrefix("Stand ") && away.rows.count <= 5 && awayJpeg.count > 1000)
        print("app tests ok")
    }
}
