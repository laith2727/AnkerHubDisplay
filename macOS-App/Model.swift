// State and logic of the menu bar app. Plain ObservableObject on purpose: @State/@Observable
// are macros that the Command Line Tools cannot expand, so this builds without Xcode.
import AppKit
import Combine
import ServiceManagement

struct Card: Equatable {
    var title: String, text: String
    var progress: Double?
    var color = "D97757"
    var size = 34.0
    var rows: [String] = []
    var background = "111111"
    var textColor = "FFFFFF"

    func jpeg() throws -> Data {
        try render(title: title, text: text, progress: progress, accent: color, textSize: size,
                   rows: rows, background: background, textColor: textColor)
    }
}

enum Widget: String, CaseIterable, Identifiable, Codable {
    case claude = "Claude Code", todos = "To-dos", upcoming = "Anstehend", weather = "Wetter", clock = "Uhrzeit", system = "System",
         pomodoro = "Pomodoro", fps = "FPS", custom = "Eigener Text"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .claude: return "sparkles"
        case .todos: return "checklist"
        case .upcoming: return "calendar.badge.clock"
        case .weather: return "cloud.sun"
        case .clock: return "clock"
        case .system: return "cpu"
        case .pomodoro: return "timer"
        case .fps: return "speedometer"
        case .custom: return "textformat"
        }
    }
    var defaultColor: String {
        switch self {
        case .claude: return "D97757"
        case .todos: return "7FB069"
        case .upcoming: return "82AAFF"
        case .weather: return "FFB86C"
        case .clock: return "E5C07B"
        case .system: return "5DA9E9"
        case .pomodoro: return "E06C75"
        case .fps: return "C678DD"
        case .custom: return "56B6C2"
        }
    }
}

struct Settings: Codable, Equatable {
    var widget = Widget.claude
    var sending = true
    var interval = 60.0
    var messageSeconds = 60.0
    var rotate = false
    var rotation: [Widget] = [.todos, .clock, .system]
    var rotateSeconds = 120.0
    var colors: [String: String] = [:]
    var background = "111111"
    var textColor = "FFFFFF"
    var customTitle = "Hallo"
    var customText = "Dein Text 🚀"
    var calendarEvents = true
    var reminders = true
    var hiddenCalendars: [String] = []
    var todosOnWake = true
    var wakeMinutes = 5.0
    var hotkeys = true
    var focusMinutes = 25.0
    var breakMinutes = 5.0
    var dailyLimit = defaultDailyLimit
    var dashboard = true
    var dashboardFile = "" // empty: find the Personal Dashboard app's data
    var dashboardDays = 14
    var awaySnapshot = true // overview on the hub when the Mac locks or sleeps
    var weatherCity = ""

    init() {}

    // Missing keys keep their default, so settings survive app updates.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let v = try? c.decode(T.self, forKey: key) { value = v }
        }
        get(.widget, &widget); get(.sending, &sending); get(.interval, &interval)
        get(.messageSeconds, &messageSeconds); get(.rotate, &rotate); get(.rotation, &rotation)
        get(.rotateSeconds, &rotateSeconds); get(.colors, &colors); get(.background, &background)
        get(.textColor, &textColor); get(.customTitle, &customTitle); get(.customText, &customText)
        get(.calendarEvents, &calendarEvents); get(.reminders, &reminders)
        get(.hiddenCalendars, &hiddenCalendars); get(.todosOnWake, &todosOnWake)
        get(.wakeMinutes, &wakeMinutes); get(.hotkeys, &hotkeys); get(.focusMinutes, &focusMinutes)
        get(.breakMinutes, &breakMinutes); get(.dailyLimit, &dailyLimit)
        get(.dashboard, &dashboard); get(.dashboardFile, &dashboardFile); get(.dashboardDays, &dashboardDays)
        get(.awaySnapshot, &awaySnapshot); get(.weatherCity, &weatherCity)
    }

    static func load(_ defaults: UserDefaults) -> Settings {
        if let data = defaults.data(forKey: "settings"), let s = try? JSONDecoder().decode(Settings.self, from: data) { return s }
        // settings of version 0.1
        var s = Settings()
        if let w = Widget(rawValue: defaults.string(forKey: "widget") ?? "") { s.widget = w }
        s.sending = defaults.object(forKey: "sending") as? Bool ?? true
        s.interval = defaults.object(forKey: "interval") as? Double ?? 60
        s.customTitle = defaults.string(forKey: "customTitle") ?? s.customTitle
        s.customText = defaults.string(forKey: "customText") ?? s.customText
        return s
    }

    /// The widget after `current` in the rotation.
    func next(after current: Widget) -> Widget {
        let list = rotation.isEmpty ? Widget.allCases : rotation
        guard let i = list.firstIndex(of: current) else { return list[0] }
        return list[(i + 1) % list.count]
    }
}

enum Page: String, CaseIterable, Identifiable {
    case overview = "Übersicht", upcoming = "Anstehend", todos = "To-dos", widgets = "Widgets", settings = "Einstellungen"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: return "display"
        case .upcoming: return "calendar.badge.clock"
        case .todos: return "checklist"
        case .widgets: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }
}

final class Model: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var settings: Settings { didSet { settingsChanged(oldValue) } }
    @Published var page: Page? = .overview
    @Published var preview: NSImage?
    @Published var status = "Bereit"
    @Published var newTodo = ""
    @Published var pomodoroEnd: Date?
    let todos = TodoStore()
    let dashboard = Dashboard()
    private var upcomingUntil = Date.distantPast
    private var pomodoroLength = 25.0

    private var claude = Card(title: "Claude Code", text: "Noch keine Meldung")
    private var push: (card: Card, until: Date)?
    private var todosUntil = Date.distantPast // the to-do list stays live while it is shown
    private var stats = SystemStats()
    private var system: Card?
    private var lastSample = Date.distantPast
    private let fps = FPSCounter()
    private var fpsValue: String?
    private var lastFPS = Date.distantPast
    private var shown: Card?
    private var sent: Card?
    private var lastAttempt = Date.distantPast
    private var urgent = true
    private var force = false
    private var busy = false
    private var failures = 0
    private var rotatedAt = Date()
    private var hubPresent = true
    private var ticks = 0
    private var server: AnyObject?
    private var timer: Timer?
    private let queue = DispatchQueue(label: "upload")
    private var activity: NSObjectProtocol?
    private var subscriptions: Set<AnyCancellable> = []
    private var hotkeys: Hotkeys?
    private let live: Bool
    let weather = WeatherStore()
    private var weatherWork: DispatchWorkItem?
    private var away: Date? // the Mac is locked or going to sleep: the hub shows the overview as of this time
    private var sleepGuard: SleepGuard?

    /// `live: false` (tests, previews) starts no server, timer or permission dialogs and never sends.
    init(live: Bool = true) {
        var loaded = Settings.load(defaults)
        if !live { loaded.sending = false }
        settings = loaded
        self.live = live
        todos.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.objectWillChange.send(); DispatchQueue.main.async { self?.refresh() } }
            .store(in: &subscriptions)
        weather.onChange = { [weak self] in self?.objectWillChange.send() }
        reloadDashboard()
        guard live else { refresh(); return }
        // keep the timer exact while the app is in the background
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "display updates")
        do {
            server = try startServer(onFailure: { [weak self] in self?.status = "Server-Fehler: \($0)" },
                                     handle: { [weak self] in self?.handle($0) ?? (503, [:]) })
        } catch {
            status = "Server-Fehler: \(error)"
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.woke() }
        }
        let locks = DistributedNotificationCenter.default()
        locks.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.goAway(sleeping: false) }
        locks.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.back() }
        sleepGuard = SleepGuard { [weak self] in
            guard let self else { return }
            self.goAway(sleeping: true)
            if !self.busy { self.sleepGuard?.release() } // nothing to upload, let the Mac sleep
        }
        weather.reload(city: settings.weatherCity, force: true)
        hotkeys = Hotkeys { [weak self] in self?.hotkey($0) }
        hotkeys?.enabled = settings.hotkeys
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        todos.start(settings)
        if CommandLine.arguments.contains("--login") { startsAtLogin = true }
        refresh(now: true)
    }

    var startsAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                status = "Autostart: \(error.localizedDescription)"
            }
        }
    }

    private func settingsChanged(_ old: Settings) {
        guard settings != old else { return }
        defaults.set(try? JSONEncoder().encode(settings), forKey: "settings")
        if settings.widget != old.widget { push = nil; todosUntil = .distantPast; upcomingUntil = .distantPast; rotatedAt = Date() }
        if settings.hotkeys != old.hotkeys { hotkeys?.enabled = settings.hotkeys }
        if settings.calendarEvents != old.calendarEvents || settings.reminders != old.reminders
            || settings.hiddenCalendars != old.hiddenCalendars || settings.dashboardDays != old.dashboardDays { todos.start(settings) }
        if (settings.dashboard, settings.dashboardFile, settings.dashboardDays)
            != (old.dashboard, old.dashboardFile, old.dashboardDays) { reloadDashboard() }
        if live && settings.weatherCity != old.weatherCity {
            weatherWork?.cancel() // not on every keystroke
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.weather.reload(city: self.settings.weatherCity, force: true)
            }
            weatherWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
        // typing and dragging a color must not upload every step, so only these go out at once
        refresh(now: settings.widget != old.widget || settings.sending != old.sending)
    }

    /// Locked or about to sleep: park an overview (appointments, to-dos, weather) on the hub. It stays
    /// there when the cable is pulled; live widgets would stand still at an old value.
    private func goAway(sleeping: Bool) {
        guard settings.awaySnapshot else { return }
        if sleeping { push = nil } // a pushed message must not keep the overview off the hub
        todos.reload()
        reloadDashboard()
        away = Date()
        refresh(now: true)
    }

    /// Unlocked: the normal widget comes back.
    private func back() {
        guard away != nil else { return }
        away = nil
        todos.reload()
        reloadDashboard()
        refresh(now: true)
    }

    private func woke() {
        away = nil
        todos.reload()
        reloadDashboard()
        // USB devices need a moment after wake
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.weather.reload(city: self.settings.weatherCity, force: true)
            if self.settings.todosOnWake { self.showTodos(minutes: self.settings.wakeMinutes) }
            self.resend()
        }
    }

    /// Upload again even if the card did not change (after wake or reconnect).
    private func resend() {
        sent = nil
        force = true
        failures = 0
        refresh(now: true)
    }

    private func tick() {
        ticks += 1
        if ticks % 5 == 0 {
            let present = findPort() != nil
            if present && !hubPresent { resend() }
            if !present { status = "Hub nicht verbunden" }
            hubPresent = present
        }
        if ticks % 300 == 0 { todos.reload() }
        if ticks % 10 == 0 { reloadDashboard() }
        if ticks % 60 == 0 { weather.reload(city: settings.weatherCity) }
        if settings.rotate && Date().timeIntervalSince(rotatedAt) >= max(settings.rotateSeconds, 15)
            && !showingMessage {
            rotatedAt = Date()
            settings.widget = settings.next(after: settings.widget)
        }
        refresh()
    }

    var upcoming: [DashboardItem] { mergeUpcoming(todos.ahead, dashboard.items) }

    func reloadDashboard() {
        guard dashboard.reload(path: settings.dashboardFile, days: settings.dashboardDays, enabled: settings.dashboard) else { return }
        // what is due today also belongs on the to-do list
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        todos.setDashboard(dashboard.items.filter { $0.date < tomorrow }.map {
            Todo(id: $0.id, title: $0.title, done: false, time: $0.allDay ? nil : $0.date, source: .event)
        })
        objectWillChange.send()
    }

    func showUpcoming(minutes: Double) {
        push = nil
        todosUntil = .distantPast
        upcomingUntil = Date() + minutes * 60
        reloadDashboard()
        refresh(now: true)
    }

    func showTodos(minutes: Double) {
        push = nil
        upcomingUntil = .distantPast
        todosUntil = Date() + minutes * 60
        refresh(now: true)
    }

    func startPomodoro(_ minutes: Double) {
        pomodoroLength = minutes
        pomodoroEnd = Date() + minutes * 60
        settings.widget = .pomodoro
        refresh(now: true)
    }

    func stopPomodoro() {
        pomodoroEnd = nil
        refresh(now: true)
    }

    func addTodo() {
        todos.add(newTodo)
        newTodo = ""
    }

    func hotkey(_ key: Hotkey) {
        switch key {
        case .next: settings.widget = settings.next(after: settings.widget)
        case .todos: showTodos(minutes: settings.wakeMinutes)
        case .upcoming: showUpcoming(minutes: settings.wakeMinutes)
        case .done:
            todos.completeFirst()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showTodos(minutes: 1) }
        case .pomodoro:
            if pomodoroEnd == nil { startPomodoro(settings.focusMinutes) } else { stopPomodoro() }
        }
    }

    private func handle(_ request: Request) -> (Int, [String: Any]) {
        guard request.isLocalHost else { return (403, ["error": "local requests only"]) }
        if request.method == "GET" && request.path == "/status" {
            return (200, ["widget": settings.widget.rawValue, "status": status, "sending": settings.sending,
                          "startsAtLogin": startsAtLogin, "title": shown?.title ?? "", "text": shown?.text ?? "",
                          "rows": shown?.rows ?? [], "writesToday": writesToday()])
        }
        guard request.method == "POST" && ["/push", "/todo"].contains(request.path) else { return (404, ["error": "not found"]) }
        guard request.isJSON else { return (415, ["error": "Content-Type must be application/json"]) }
        let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any]
        if request.path == "/todo" {
            guard let title = json?["title"] as? String, !title.isEmpty else { return (400, ["error": "need title"]) }
            todos.add(String(title.prefix(200)))
            return (200, ["ok": true])
        }
        guard let json, let title = json["title"] as? String, let text = json["text"] as? String else {
            return (400, ["error": "need title and text"])
        }
        let card = Card(title: String(title.prefix(40)), text: String(text.prefix(200)),
                        progress: json["progress"] as? Double, color: json["color"] as? String ?? "D97757",
                        background: settings.background, textColor: settings.textColor)
        if card.title == "Claude Code" { claude = card }
        let seconds = min(max(json["seconds"] as? Double ?? settings.messageSeconds, 5), 86_400)
        push = (card, Date() + seconds)
        todosUntil = .distantPast
        upcomingUntil = .distantPast
        failures = 0
        refresh(now: true)
        return (200, ["ok": true])
    }

    func color(of widget: Widget) -> String { settings.colors[widget.rawValue] ?? widget.defaultColor }

    private func styled(_ widget: Widget, _ title: String, _ text: String, progress: Double? = nil,
                        size: Double = 34, rows: [String] = []) -> Card {
        Card(title: title, text: text, progress: progress, color: color(of: widget), size: size, rows: rows,
             background: settings.background, textColor: settings.textColor)
    }

    private var showingMessage: Bool { away != nil || todosUntil > Date() || upcomingUntil > Date() || push.map { $0.until > Date() } == true }

    private func current() -> Card {
        if settings.widget != .fps || away != nil { fps.stop() }
        if let push, push.until > Date() { return push.card }
        if let away { return awayCard(since: away) }
        if todosUntil > Date() { return card(for: .todos) }
        if upcomingUntil > Date() { return card(for: .upcoming) }
        return card(for: settings.widget)
    }

    /// Appointments, to-dos and weather in five lines, with the time of the snapshot.
    func awayCard(since: Date) -> Card {
        var rows: [String] = []
        if let w = weather.report, since.timeIntervalSince(w.at) < 3 * 3600 { rows.append(w.line) }
        rows += upcoming.prefix(3).map { "\($0.when())  \($0.title)" }
        rows += todos.list.filter { !$0.done && $0.source != .event }.prefix(max(5 - rows.count, 0)).map { "☐ \($0.title)" }
        return styled(.upcoming, "Stand \(since.formatted(date: .omitted, time: .shortened))", rows.isEmpty ? "Nichts geplant" : "", rows: rows)
    }

    func card(for widget: Widget) -> Card {
        switch widget {
        case .claude:
            var card = claude
            card.background = settings.background
            card.textColor = settings.textColor
            return card
        case .todos:
            let list = todos.list
            let open = list.filter { !$0.done }.count
            return styled(.todos, open == 0 ? "To-dos" : "To-dos · \(open) offen",
                          list.isEmpty ? "Alles erledigt 🎉" : "", rows: todoRows(list))
        case .upcoming:
            let items = upcoming
            var rows = items.prefix(items.count > 5 ? 4 : 5).map { "\($0.when())  \($0.title)" }
            if items.count > 5 { rows.append("+ \(items.count - 4) weitere") }
            return styled(.upcoming, "Anstehend", items.isEmpty ? "Nichts geplant" : "", rows: rows)
        case .weather:
            guard let w = weather.report else {
                let hint = settings.weatherCity.isEmpty ? "Ort in den Einstellungen eintragen" : weather.message.isEmpty ? "Lade …" : weather.message
                return styled(.weather, "Wetter", hint, size: 28)
            }
            return styled(.weather, w.place, "\(w.symbol) \(Int(w.temp.rounded()))°\n\(w.text)  \(w.range)", size: 44)
        case .clock:
            let now = Date()
            return styled(.clock, now.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                          now.formatted(date: .omitted, time: .shortened), size: 96)
        case .system:
            // sampled once per interval, so the values are averages and the card changes rarely
            if Date().timeIntervalSince(lastSample) >= (system == nil ? 2 : settings.interval) {
                let s = stats.sample()
                if lastSample != .distantPast {
                    let rate = { (b: Double) in b >= 1e6 ? String(format: "%.1f MB/s", b / 1e6) : String(format: "%.0f KB/s", b / 1e3) }
                    system = styled(.system, "System", String(format: "CPU %.0f %%\nRAM %.0f %%\n↓ %@  ↑ %@", s.cpu * 100, s.ram * 100, rate(s.rx), rate(s.tx)),
                                    progress: s.cpu, size: 30)
                }
                lastSample = Date()
            }
            return system ?? styled(.system, "System", "Messe …")
        case .pomodoro:
            guard let pomodoroEnd else { return styled(.pomodoro, "Pomodoro", "Nicht gestartet") }
            let left = pomodoroEnd.timeIntervalSinceNow
            if left <= 0 { return styled(.pomodoro, "Pomodoro", "Fertig! ☕️", progress: 1) }
            return styled(.pomodoro, "Pomodoro", "noch \(Int((left / 60).rounded(.up))) min",
                          progress: 1 - (left / 60).rounded(.up) / pomodoroLength, size: 56)
        case .fps:
            guard fps.allowed else {
                fps.start() // asks once
                return styled(.fps, "Bildrate", "Bildschirmaufnahme in den Systemeinstellungen erlauben")
            }
            fps.start()
            // first value after 5 s, then one average per interval
            if Date().timeIntervalSince(lastFPS) >= (fpsValue == nil ? 5 : settings.interval) {
                let value = fps.average()
                if lastFPS != .distantPast { fpsValue = String(format: "%.0f FPS", value) }
                lastFPS = Date()
            }
            return fpsValue.map { styled(.fps, "Bildrate (Mittel)", $0, size: 72) } ?? styled(.fps, "Bildrate", "Messe …")
        case .custom:
            return styled(.custom, settings.customTitle, settings.customText)
        }
    }

    /// Updates the preview and uploads when due. `now` skips the widget interval;
    /// the 5 second minimum and the unchanged-image check live in send().
    func refresh(now: Bool = false) {
        if now { urgent = true }
        let card = current()
        if card != shown, let jpeg = try? card.jpeg() {
            shown = card
            preview = NSImage(data: jpeg)
        }
        if card == sent { urgent = false }
        guard settings.sending, !busy, card != sent, !["Messe …", "Lade …"].contains(card.text) else { return } // placeholders are not worth a write
        let since = Date().timeIntervalSince(lastAttempt)
        // errors back off from 5 s up to 5 min
        if failures > 0 && since < min(5 * pow(2, Double(min(failures, 6))), 300) { return }
        // Pushed messages go out at once, widgets wait for their interval.
        guard urgent || (since >= 5 && (showingMessage || since >= settings.interval)) else { return }
        busy = true
        urgent = false
        lastAttempt = Date()
        status = "Sende …"
        let forced = force, limit = settings.dailyLimit
        force = false
        queue.async {
            var failure: String?
            do {
                guard let path = findPort() else { throw Failure("Hub nicht verbunden") }
                try send(try card.jpeg(), portPath: path, force: forced, dailyLimit: limit)
            } catch {
                failure = "\(error)"
            }
            DispatchQueue.main.async {
                self.busy = false
                if let failure {
                    self.failures += 1
                    self.status = failure
                } else {
                    self.failures = 0
                    self.sent = card
                    self.status = "Gesendet \(Date().formatted(date: .omitted, time: .standard))"
                }
                if self.sleepGuard?.waiting == true {
                    if failure == nil && self.away != nil { self.refresh(now: true) } // the overview may have changed meanwhile
                    if !self.busy { self.sleepGuard?.release() }
                }
            }
        }
    }

    /// Undoes everything the app changed, then quits.
    func resetEverything() {
        settings.sending = false
        startsAtLogin = false
        queue.sync {
            if let path = findPort() { try? removeOwnImage(portPath: path) }
        }
        todos.deleteAll()
        if let id = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: id) }
        NSApp.terminate(nil)
    }
}
