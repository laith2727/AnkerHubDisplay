// Upcoming entries from a Personal Dashboard (github.com/laith2727/personal-dashboard), read only.
// Source: the Mac app's local data file, or any unencrypted export with the same layout.
// Only calendar, project deadlines, content plan and open invoices are decoded; nothing else.
import Foundation

struct DashboardItem: Equatable, Identifiable {
    enum Kind: String { case appointment = "calendar", task = "checklist", deadline = "flag", content = "megaphone", invoice = "eurosign.circle" }
    let id: String
    var title: String
    var date: Date
    var allDay: Bool
    var kind: Kind

    /// "Heute 14:00", "Morgen", "Di 16.12."
    func when(now: Date = Date()) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let time = allDay ? "" : " " + date.formatted(date: .omitted, time: .shortened)
        if days < 0 { return "Überfällig" }
        if days == 0 { return "Heute" + time }
        if days == 1 { return "Morgen" + time }
        let format = DateFormatter()
        format.locale = Locale(identifier: "de_DE")
        format.dateFormat = "EE d.M."
        return format.string(from: date) + time
    }
}

/// Dart writes "2026-12-16T13:00:00.000Z" for UTC and drops the Z for local or date-only values.
func dashboardDate(_ value: String?, allDay: Bool) -> Date? {
    guard let value, value.count >= 10 else { return nil }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    if allDay || value.count == 10 {
        format.dateFormat = "yyyy-MM-dd" // the calendar day as written
        return format.date(from: String(value.prefix(10)))
    }
    if value.hasSuffix("Z") || value.dropFirst(19).contains(where: { $0 == "+" || $0 == "-" }) {
        format.timeZone = TimeZone(identifier: "UTC")
    }
    format.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return format.date(from: String(value.prefix(19)))
}

private struct DashboardFile: Decodable {
    struct Entry: Decodable {
        var id: String?, titel: String?, typ: String?, datum_zeit: String?, ganztaegig: Bool?, erledigt: Bool?, _geloescht: Bool?
    }
    struct Project: Decodable { var id: String?, titel: String?, status: String?, deadline: String? }
    struct Content: Decodable { var id: String?, titel: String?, status: String?, geplant_fuer: String? }
    struct Document: Decodable { var id: String?, typ: String?, nummer: String?, status: String?, faellig_am: String? }
    var kalender: [Entry]?, projekte: [Project]?, content_plan: [Content]?, dokumente: [Document]?
}

/// Open entries up to `days` ahead. Overdue tasks, deadlines and invoices stay until done.
func parseDashboard(_ data: Data, days: Int, now: Date = Date()) throws -> [DashboardItem] {
    let file = try JSONDecoder().decode(DashboardFile.self, from: data)
    guard file.kalender != nil || file.projekte != nil || file.content_plan != nil || file.dokumente != nil else {
        throw Failure("Keine Personal-Dashboard-Daten (ist die Datei verschlüsselt?)")
    }
    var items: [DashboardItem] = []
    func add(_ id: String?, _ title: String?, _ date: String?, allDay: Bool, _ kind: DashboardItem.Kind) {
        guard let date = dashboardDate(date, allDay: allDay), let title, !title.isEmpty else { return }
        items.append(DashboardItem(id: "\(kind.rawValue)-\(id ?? title)", title: title, date: date, allDay: allDay, kind: kind))
    }
    for e in file.kalender ?? [] where e._geloescht != true && e.erledigt != true {
        add(e.id, e.titel, e.datum_zeit, allDay: e.ganztaegig == true, e.typ == "task" ? .task : .appointment)
    }
    let finished: Set = ["erledigt", "veroeffentlicht", "veröffentlicht", "bezahlt", "storniert", "abgebrochen", "entwurf"]
    for p in file.projekte ?? [] where !finished.contains(p.status ?? "") { add(p.id, p.titel, p.deadline, allDay: true, .deadline) }
    for c in file.content_plan ?? [] where !finished.contains(c.status ?? "") {
        add(c.id, c.titel, c.geplant_fuer, allDay: (c.geplant_fuer ?? "").contains("T00:00:00"), .content)
    }
    for d in file.dokumente ?? [] where d.typ == "rechnung" && !finished.contains(d.status ?? "") {
        add(d.id, "Rechnung \(d.nummer ?? "") fällig", d.faellig_am, allDay: true, .invoice)
    }
    let today = Calendar.current.startOfDay(for: now)
    let end = Calendar.current.date(byAdding: .day, value: days + 1, to: today)!
    return items.filter { item in
        item.date < end && (item.date >= today || item.kind == .task || item.kind == .deadline || item.kind == .invoice)
    }.sorted { $0.date < $1.date }
}

/// Calendar events and dashboard entries in one list; the same appointment only once.
func mergeUpcoming(_ calendar: [DashboardItem], _ dashboard: [DashboardItem]) -> [DashboardItem] {
    let known = Set(calendar.map { "\($0.title.lowercased())|\(Int($0.date.timeIntervalSince1970 / 60))" })
    return (calendar + dashboard.filter { !known.contains("\($0.title.lowercased())|\(Int($0.date.timeIntervalSince1970 / 60))") })
        .sorted { $0.date < $1.date }
}

final class Dashboard {
    private(set) var items: [DashboardItem] = []
    private(set) var message = ""
    private(set) var file: URL?
    private var stamp = ""

    /// Where the Personal Dashboard Mac app keeps its data; the newest account wins.
    static func defaultFile() -> URL? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "io.github.laith2727.personaldashboard")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("personal_dashboard_daten") && $0.pathExtension == "json" }
            .max { modified($0) < modified($1) }
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    /// Reads the file again only when it (or the day, or the settings) changed. True if the list changed.
    func reload(path: String, days: Int, enabled: Bool) -> Bool {
        let before = (items, message)
        file = !enabled ? nil : path.isEmpty ? Self.defaultFile() : URL(fileURLWithPath: path)
        guard let file else {
            (items, message, stamp) = ([], enabled ? "Kein Personal Dashboard gefunden" : "", "")
            return before != (items, message)
        }
        let file2 = URL(fileURLWithPath: file.path) // fresh URL, resource values are cached per instance
        let newStamp = "\(file.path) \(Self.modified(file2).timeIntervalSince1970) \(days) \(Calendar.current.startOfDay(for: Date()))"
        guard newStamp != stamp else { return false }
        do {
            items = try parseDashboard(Data(contentsOf: file2), days: days)
            message = items.isEmpty ? "In den nächsten \(days) Tagen steht nichts an" : ""
            stamp = newStamp
        } catch {
            // the app may be writing right now: keep the old list and try again
            message = (error as? Failure)?.description ?? "Datei nicht lesbar"
        }
        return before != (items, message)
    }
}
