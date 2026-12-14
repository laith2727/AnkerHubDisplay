// Menu bar app. Plain ObservableObject on purpose: @State/@Observable are macros that
// the Command Line Tools cannot expand, so this builds without Xcode.
import AppKit
import ServiceManagement
import SwiftUI

struct Card: Equatable {
    var title: String, text: String
    var progress: Double?
    var color = "D97757"
    var size = 34.0

    func jpeg() throws -> Data { try render(title: title, text: text, progress: progress, accent: color, textSize: size) }
}

enum Widget: String, CaseIterable, Identifiable {
    case claude = "Claude Code", clock = "Uhrzeit", system = "System", pomodoro = "Pomodoro", fps = "FPS", custom = "Eigener Text"
    var id: String { rawValue }
}

final class Model: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var widget: Widget { didSet { defaults.set(widget.rawValue, forKey: "widget"); push = nil; refresh(now: true) } }
    @Published var sending: Bool { didSet { defaults.set(sending, forKey: "sending"); refresh(now: true) } }
    @Published var interval: Double { didSet { defaults.set(interval, forKey: "interval") } }
    @Published var customTitle: String { didSet { defaults.set(customTitle, forKey: "customTitle") } }
    @Published var customText: String { didSet { defaults.set(customText, forKey: "customText") } }
    @Published var preview: NSImage?
    @Published var status = "Bereit"
    @Published var pomodoroEnd: Date?
    private var pomodoroLength = 25.0

    private var claude = Card(title: "Claude Code", text: "Noch keine Meldung")
    private var push: (card: Card, until: Date)?
    private var stats = SystemStats()
    private var system = Card(title: "System", text: "Messe …")
    private var lastSample = Date.distantPast
    private let fps = FPSCounter()
    private var fpsCard = Card(title: "Bildrate", text: "Messe …", color: "C678DD")
    private var lastFPS = Date.distantPast
    private var shown: Card?
    private var sent: Card?
    private var lastAttempt = Date.distantPast
    private var urgent = true
    private var busy = false
    private var server: AnyObject?
    private var timer: Timer?
    private let queue = DispatchQueue(label: "upload")
    private var activity: NSObjectProtocol?

    init() {
        widget = Widget(rawValue: defaults.string(forKey: "widget") ?? "") ?? .claude
        sending = defaults.object(forKey: "sending") as? Bool ?? true
        interval = defaults.object(forKey: "interval") as? Double ?? 60
        customTitle = defaults.string(forKey: "customTitle") ?? "Hallo"
        customText = defaults.string(forKey: "customText") ?? "Dein Text 🚀"
        // keep the timer exact while the app is in the background
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "display updates")
        do {
            server = try startServer(onFailure: { [weak self] in self?.status = "Server-Fehler: \($0)" },
                                     handle: { [weak self] in self?.handle($0) ?? (503, [:]) })
        } catch {
            status = "Server-Fehler: \(error)"
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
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

    func startPomodoro(_ minutes: Double) {
        pomodoroLength = minutes
        pomodoroEnd = Date() + minutes * 60
        widget = .pomodoro
    }

    private func handle(_ request: Request) -> (Int, [String: Any]) {
        guard request.isLocalHost else { return (403, ["error": "local requests only"]) }
        if request.method == "GET" && request.path == "/status" {
            return (200, ["widget": widget.rawValue, "status": status, "sending": sending, "startsAtLogin": startsAtLogin,
                          "title": shown?.title ?? "", "text": shown?.text ?? ""])
        }
        guard request.method == "POST" && request.path == "/push" else { return (404, ["error": "not found"]) }
        guard request.isJSON else { return (415, ["error": "Content-Type must be application/json"]) }
        guard let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any],
              let title = json["title"] as? String, let text = json["text"] as? String else {
            return (400, ["error": "need title and text"])
        }
        let card = Card(title: String(title.prefix(40)), text: String(text.prefix(200)),
                        progress: json["progress"] as? Double, color: json["color"] as? String ?? "D97757")
        if card.title == "Claude Code" { claude = card }
        let seconds = min(max(json["seconds"] as? Double ?? 60, 5), 86_400)
        push = (card, Date() + seconds)
        refresh(now: true)
        return (200, ["ok": true])
    }

    private func current() -> Card {
        if widget != .fps { fps.stop() }
        if let push, push.until > Date() { return push.card }
        switch widget {
        case .claude:
            return claude
        case .clock:
            let now = Date()
            return Card(title: now.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                        text: now.formatted(date: .omitted, time: .shortened), size: 96)
        case .system:
            // sampled once per interval, so the values are averages and the card changes rarely
            if Date().timeIntervalSince(lastSample) >= (system.text == "Messe …" ? 2 : interval) {
                let s = stats.sample()
                if lastSample != .distantPast {
                    let rate = { (b: Double) in b >= 1e6 ? String(format: "%.1f MB/s", b / 1e6) : String(format: "%.0f KB/s", b / 1e3) }
                    system = Card(title: "System", text: String(format: "CPU %.0f %%\nRAM %.0f %%\n↓ %@  ↑ %@", s.cpu * 100, s.ram * 100, rate(s.rx), rate(s.tx)),
                                  progress: s.cpu, color: "5DA9E9", size: 30)
                }
                lastSample = Date()
            }
            return system
        case .pomodoro:
            guard let pomodoroEnd else { return Card(title: "Pomodoro", text: "Nicht gestartet", color: "E06C75") }
            let left = pomodoroEnd.timeIntervalSinceNow
            if left <= 0 { return Card(title: "Pomodoro", text: "Fertig! ☕️", progress: 1, color: "7FB069") }
            return Card(title: "Pomodoro", text: "noch \(Int((left / 60).rounded(.up))) min",
                        progress: 1 - (left / 60).rounded(.up) / pomodoroLength, color: "E06C75", size: 56)
        case .fps:
            guard fps.allowed else {
                fps.start() // asks once
                return Card(title: "Bildrate", text: "Bildschirmaufnahme in den Systemeinstellungen erlauben", color: "C678DD")
            }
            fps.start()
            // first value after 5 s, then one average per interval
            if Date().timeIntervalSince(lastFPS) >= (fpsCard.text == "Messe …" ? 5 : interval) {
                let value = fps.average()
                if lastFPS != .distantPast {
                    fpsCard = Card(title: "Bildrate (Mittel)", text: String(format: "%.0f FPS", value), color: "C678DD", size: 72)
                }
                lastFPS = Date()
            }
            return fpsCard
        case .custom:
            return Card(title: customTitle, text: customText)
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
        guard sending, !busy, card != sent, card.text != "Messe …" else { return } // placeholders are not worth a write
        // Pushed messages and finished timers go out at once, widgets wait for their interval.
        let pushed = push.map { $0.until > Date() } ?? false
        guard urgent || pushed || Date().timeIntervalSince(lastAttempt) >= max(interval, 5) else { return }
        guard urgent || Date().timeIntervalSince(lastAttempt) >= 5 else { return }
        busy = true
        urgent = false
        lastAttempt = Date()
        status = "Sende …"
        queue.async {
            var failure: String?
            do {
                guard let path = findPort() else { throw Failure("Hub-Display nicht gefunden") }
                try send(try card.jpeg(), portPath: path)
            } catch {
                failure = "\(error)"
            }
            DispatchQueue.main.async {
                self.busy = false
                if let failure {
                    self.status = failure
                } else {
                    self.sent = card
                    self.status = "Gesendet \(Date().formatted(date: .omitted, time: .standard))"
                }
            }
        }
    }
}

struct MenuView: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let preview = model.preview {
                Image(nsImage: preview).resizable().frame(width: 280, height: 210).cornerRadius(8)
                    .accessibilityLabel("Vorschau des Hub-Displays")
            }
            Picker("Widget", selection: $model.widget) {
                ForEach(Widget.allCases) { Text($0.rawValue).tag($0) }
            }
            if model.widget == .custom {
                TextField("Titel", text: $model.customTitle)
                TextField("Text oder Emoji", text: $model.customText)
                Button("Jetzt anzeigen") { model.refresh(now: true) }
            }
            if model.widget == .pomodoro {
                HStack {
                    Button("25 min Fokus") { model.startPomodoro(25) }
                    Button("5 min Pause") { model.startPomodoro(5) }
                    Button("Stopp") { model.pomodoroEnd = nil; model.refresh(now: true) }
                }
            }
            Picker("Aktualisieren", selection: $model.interval) {
                Text("alle 15 s").tag(15.0)
                Text("jede Minute").tag(60.0)
                Text("alle 5 min").tag(300.0)
            }
            Toggle("An den Hub senden", isOn: $model.sending)
            Toggle("Beim Anmelden starten", isOn: $model.startsAtLogin)
            Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Button("Beenden") { NSApp.terminate(nil) }
        }
        .padding(12)
        .frame(width: 304)
    }
}

@main
struct AnkerHubDisplayApp: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra("AnkerHubDisplay", systemImage: "display") { MenuView(model: model) }
            .menuBarExtraStyle(.window)
    }
}
