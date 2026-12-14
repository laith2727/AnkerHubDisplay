// Own to-dos (stored locally) plus today's calendar events and due reminders (EventKit).
import EventKit
import Foundation

struct Todo: Identifiable, Equatable {
    enum Source: Equatable { case own, reminder, event }
    let id: String
    var title: String
    var done: Bool
    var time: Date?
    var source: Source
}

private struct OwnTodo: Codable {
    var id = UUID().uuidString
    var title: String
    var done = false
}

/// Up to five lines for the display: open entries first, the rest counted.
func todoRows(_ list: [Todo], limit: Int = 5) -> [String] {
    let sorted = list.filter { !$0.done } + list.filter(\.done)
    var rows = sorted.prefix(sorted.count > limit ? limit - 1 : limit).map { todo in
        let mark = todo.source == .event ? "◦" : todo.done ? "☑︎" : "☐"
        let time = todo.time.map { $0.formatted(date: .omitted, time: .shortened) + " " } ?? ""
        return "\(mark) \(time)\(todo.title)"
    }
    if sorted.count > limit { rows.append("+ \(sorted.count - rows.count) weitere") }
    return rows
}

final class TodoStore: ObservableObject {
    @Published private(set) var list: [Todo] = []
    @Published private(set) var calendars: [(id: String, name: String)] = []
    @Published private(set) var access = ""
    @Published private(set) var ahead: [DashboardItem] = [] // calendar events of the coming days
    private let events = EKEventStore()
    private var settings = Settings()
    private var observer: NSObjectProtocol?
    private var own: [OwnTodo] = []
    private var external: [Todo] = []
    private var fromDashboard: [Todo] = []
    private var live = false

    private let file: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "AnkerHubDisplay")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "todos.json")
    }()

    init() {
        if let data = try? Data(contentsOf: file) {
            if let decoded = try? JSONDecoder().decode([OwnTodo].self, from: data) { own = decoded }
            // keep an unreadable file instead of overwriting it with an empty list
            else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970))")) }
        }
        publish()
    }

    func start(_ settings: Settings) {
        self.settings = settings
        live = true
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: events, queue: .main) { [weak self] _ in self?.reload() }
        }
        Task { @MainActor in
            // the system shows each permission dialog only once
            if settings.calendarEvents { _ = try? await events.requestFullAccessToEvents() }
            if settings.reminders { _ = try? await events.requestFullAccessToReminders() }
            reload()
        }
    }

    private func granted(_ type: EKEntityType) -> Bool { EKEventStore.authorizationStatus(for: type) == .fullAccess }

    func reload() {
        guard live else { return }
        var found: [Todo] = []
        var missing: [String] = []
        if settings.calendarEvents && !granted(.event) { missing.append("Kalender") }
        if settings.reminders && !granted(.reminder) { missing.append("Erinnerungen") }
        access = missing.isEmpty ? "" : "Kein Zugriff auf " + missing.joined(separator: " und ")
        let shown = { (c: EKCalendar) in !self.settings.hiddenCalendars.contains(c.calendarIdentifier) }
        calendars = ((granted(.event) ? events.calendars(for: .event) : []) + (granted(.reminder) ? events.calendars(for: .reminder) : []))
            .map { ($0.calendarIdentifier, $0.title) }
        let now = Date(), end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        var coming: [DashboardItem] = []
        if settings.calendarEvents && granted(.event) {
            let last = Calendar.current.date(byAdding: .day, value: settings.dashboardDays, to: end)!
            let chosen = events.calendars(for: .event).filter(shown)
            if !chosen.isEmpty {
                coming = events.events(matching: events.predicateForEvents(withStart: now, end: last, calendars: chosen)).map {
                    DashboardItem(id: "cal-\($0.calendarItemIdentifier)-\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Termin",
                                  date: $0.startDate, allDay: $0.isAllDay, kind: .appointment)
                }
            }
        }
        ahead = coming
        if settings.calendarEvents && granted(.event) {
            let selected = events.calendars(for: .event).filter(shown)
            if !selected.isEmpty {
                found += events.events(matching: events.predicateForEvents(withStart: now, end: end, calendars: selected))
                    .sorted { $0.startDate < $1.startDate }
                    .map { Todo(id: $0.calendarItemIdentifier + "\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Termin",
                                done: false, time: $0.isAllDay ? nil : $0.startDate, source: .event) }
            }
        }
        let lists = settings.reminders && granted(.reminder) ? events.calendars(for: .reminder).filter(shown) : []
        guard !lists.isEmpty else { external = found; publish(); return }
        events.fetchReminders(matching: events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: lists)) { [weak self] reminders in
            let due = (reminders ?? []).map {
                Todo(id: $0.calendarItemIdentifier, title: $0.title ?? "Erinnerung", done: false,
                     time: $0.dueDateComponents?.hour == nil ? nil : $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                     source: .reminder)
            }
            DispatchQueue.main.async { self?.external = found + due; self?.publish() }
        }
    }

    private func publish() {
        list = external + fromDashboard + own.map { Todo(id: $0.id, title: $0.title, done: $0.done, time: nil, source: .own) }
    }

    private func save() {
        try? JSONEncoder().encode(own).write(to: file, options: .atomic)
        publish()
    }

    func setDashboard(_ todos: [Todo]) {
        fromDashboard = todos
        publish()
    }

    func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        own.append(OwnTodo(title: title))
        save()
    }

    func toggle(_ todo: Todo) {
        switch todo.source {
        case .own:
            guard let i = own.firstIndex(where: { $0.id == todo.id }) else { return }
            own[i].done.toggle()
            save()
        case .reminder:
            guard let reminder = events.calendarItem(withIdentifier: todo.id) as? EKReminder else { return }
            reminder.isCompleted = true
            try? events.save(reminder, commit: true)
            reload()
        case .event:
            break
        }
    }

    func completeFirst() {
        if let todo = list.first(where: { !$0.done && $0.source != .event }) { toggle(todo) }
    }

    func rename(_ id: String, _ title: String) {
        guard let i = own.firstIndex(where: { $0.id == id }) else { return }
        own[i].title = title
        save()
    }

    func delete(_ id: String) {
        own.removeAll { $0.id == id }
        save()
    }

    func removeDone() {
        own.removeAll(where: \.done)
        save()
    }

    func move(_ id: String, by offset: Int) {
        guard let i = own.firstIndex(where: { $0.id == id }), own.indices.contains(i + offset) else { return }
        own.swapAt(i, i + offset)
        save()
    }

    func deleteAll() { try? FileManager.default.removeItem(at: file) }
}
