import AppKit
import SwiftUI
import UniformTypeIdentifiers

private extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

private func colorBinding(_ get: @escaping () -> String, _ set: @escaping (String) -> Void) -> Binding<Color> {
    Binding(get: { Color(hex: get()) }, set: { set($0.hex) })
}

struct Preview: View {
    @ObservedObject var model: Model
    var width: CGFloat

    var body: some View {
        if let image = model.preview {
            Image(nsImage: image).resizable().frame(width: width, height: width * 0.75).cornerRadius(10)
                .accessibilityLabel("Vorschau des Hub-Displays")
        }
    }
}

struct TodoList: View {
    @ObservedObject var model: Model
    var editable = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Neues To-do", text: $model.newTodo).onSubmit { model.addTodo() }
                Button("Hinzufügen") { model.addTodo() }.disabled(model.newTodo.isEmpty)
            }
            if model.todos.list.isEmpty { Text("Alles erledigt 🎉").foregroundStyle(.secondary) }
            ForEach(model.todos.list) { todo in
                HStack(spacing: 8) {
                    if todo.source == .event {
                        Image(systemName: "calendar").foregroundStyle(.secondary).frame(width: 18)
                    } else {
                        Button { model.todos.toggle(todo) } label: {
                            Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                        }
                        .buttonStyle(.plain).frame(width: 18)
                        .accessibilityLabel(todo.done ? "Wieder öffnen" : "Abhaken")
                    }
                    if let time = todo.time { Text(time, style: .time).monospacedDigit().foregroundStyle(.secondary) }
                    if editable && todo.source == .own {
                        TextField("Titel", text: Binding(get: { todo.title }, set: { model.todos.rename(todo.id, $0) }))
                            .textFieldStyle(.plain)
                        Button { model.todos.move(todo.id, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.plain).accessibilityLabel("Nach oben")
                        Button { model.todos.move(todo.id, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.plain).accessibilityLabel("Nach unten")
                        Button { model.todos.delete(todo.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).accessibilityLabel("Löschen")
                    } else {
                        Text(todo.title).strikethrough(todo.done).lineLimit(1)
                        Spacer()
                    }
                }
            }
            if !model.todos.access.isEmpty {
                HStack {
                    Text(model.todos.access).font(.caption).foregroundStyle(.secondary)
                    Button("Systemeinstellungen") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
                    }.font(.caption)
                }
            }
        }
    }
}

struct UpcomingList: View {
    @ObservedObject var model: Model
    var limit = 100

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.upcoming.prefix(limit)) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.kind.rawValue).frame(width: 18).foregroundStyle(.secondary)
                    Text(item.when()).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    Text(item.title).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            if model.upcoming.isEmpty { Text("Nichts geplant").foregroundStyle(.secondary) }
            if !model.dashboard.message.isEmpty { Text(model.dashboard.message).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct UpcomingPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            UpcomingList(model: model)
            HStack {
                Button("Auf dem Hub zeigen") { model.showUpcoming(minutes: model.settings.wakeMinutes) }
                Button("Personal Dashboard öffnen") { openDashboard() }
            }
            Divider()
            Toggle("Personal Dashboard verbinden", isOn: $model.settings.dashboard)
            Stepper("Vorschau: \(model.settings.dashboardDays) Tage", value: $model.settings.dashboardDays, in: 1...90)
            HStack {
                Button("Andere Datei wählen …") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    panel.message = "Unverschlüsselte Datendatei oder Sicherung aus Personal Dashboard"
                    if panel.runModal() == .OK, let url = panel.url { model.settings.dashboardFile = url.path }
                }
                if !model.settings.dashboardFile.isEmpty { Button("Automatisch finden") { model.settings.dashboardFile = "" } }
            }
            Text(model.dashboard.file?.lastPathComponent ?? "Nicht verbunden").font(.caption).foregroundStyle(.secondary)
            Text("Gelesen werden nur Termine, Projektfristen, Content-Plan und offene Rechnungen. Geschrieben wird nichts.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func openDashboard() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.github.laith2727.personaldashboard") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        } else {
            NSWorkspace.shared.open(URL(string: "https://personaldashboard.duckdns.org")!)
        }
    }
}

struct MenuView: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Preview(model: model, width: 280)
            Picker("Widget", selection: $model.settings.widget) {
                ForEach(Widget.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("An den Hub senden", isOn: $model.settings.sending)
            if !model.upcoming.isEmpty {
                Divider()
                Text("Anstehend").font(.headline)
                UpcomingList(model: model, limit: 4)
            }
            Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Button("App öffnen") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Beenden") { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 304)
    }
}

struct OverviewPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                Preview(model: model, width: 360)
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.status).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text("Heute \(writesToday()) Uploads von höchstens \(model.settings.dailyLimit)").font(.caption).foregroundStyle(.secondary)
                    Toggle("An den Hub senden", isOn: $model.settings.sending)
                }
            }
            Text("Anzeigen").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], alignment: .leading) {
                ForEach(Widget.allCases) { widget in
                    Button { model.settings.widget = widget } label: {
                        Label(widget.rawValue, systemImage: widget.symbol).frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.bordered)
                    .tint(model.settings.widget == widget ? .accentColor : nil)
                }
            }
            Text("Heute").font(.headline)
            TodoList(model: model, editable: false)
        }
    }
}

struct TodosPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TodoList(model: model)
            HStack {
                Button("Erledigte entfernen") { model.todos.removeDone() }
                Button("Kalender neu laden") { model.todos.reload() }
                Button("Auf dem Hub zeigen") { model.showTodos(minutes: model.settings.wakeMinutes) }
            }
            Divider()
            Toggle("Termine von heute aus dem Kalender", isOn: $model.settings.calendarEvents)
            Toggle("Fällige Erinnerungen (abhaken wirkt auch in Erinnerungen)", isOn: $model.settings.reminders)
            Toggle("Beim Aufklappen des Macs die To-dos zeigen", isOn: $model.settings.todosOnWake)
            Stepper("Dauer: \(Int(model.settings.wakeMinutes)) min", value: $model.settings.wakeMinutes, in: 1...60)
            if !model.todos.calendars.isEmpty {
                Text("Kalender und Listen").font(.headline)
                ForEach(model.todos.calendars, id: \.id) { calendar in
                    Toggle(calendar.name, isOn: Binding(
                        get: { !model.settings.hiddenCalendars.contains(calendar.id) },
                        set: { on in
                            if on { model.settings.hiddenCalendars.removeAll { $0 == calendar.id } }
                            else { model.settings.hiddenCalendars.append(calendar.id) }
                        }))
                }
            }
        }
    }
}

struct WidgetsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Preview(model: model, width: 280)
            Picker("Aktives Widget", selection: $model.settings.widget) {
                ForEach(Widget.allCases) { Text($0.rawValue).tag($0) }
            }.frame(maxWidth: 320)

            Text("Farben und Reihenfolge im Wechsel").font(.headline)
            ForEach(Widget.allCases) { widget in
                HStack {
                    Label(widget.rawValue, systemImage: widget.symbol).frame(width: 150, alignment: .leading)
                    ColorPicker("Farbe \(widget.rawValue)", selection: colorBinding(
                        { model.color(of: widget) }, { model.settings.colors[widget.rawValue] = $0 }), supportsOpacity: false)
                        .labelsHidden()
                    Toggle("im Wechsel", isOn: Binding(
                        get: { model.settings.rotation.contains(widget) },
                        set: { on in
                            if on { model.settings.rotation.append(widget) } else { model.settings.rotation.removeAll { $0 == widget } }
                        }))
                    if let i = model.settings.rotation.firstIndex(of: widget) { Text("Platz \(i + 1)").foregroundStyle(.secondary) }
                }
            }
            Toggle("Widgets automatisch wechseln", isOn: $model.settings.rotate)
            Stepper("Wechsel alle \(Int(model.settings.rotateSeconds)) s", value: $model.settings.rotateSeconds, in: 15...3600, step: 15)

            Divider()
            HStack {
                ColorPicker("Hintergrund", selection: colorBinding({ model.settings.background }, { model.settings.background = $0 }), supportsOpacity: false)
                ColorPicker("Schrift", selection: colorBinding({ model.settings.textColor }, { model.settings.textColor = $0 }), supportsOpacity: false)
                Button("Standardfarben") {
                    model.settings.colors = [:]
                    model.settings.background = "111111"
                    model.settings.textColor = "FFFFFF"
                }
            }

            Divider()
            Text("Eigener Text").font(.headline)
            TextField("Titel", text: $model.settings.customTitle)
            TextField("Text oder Emoji", text: $model.settings.customText)

            Text("Wetter").font(.headline)
            TextField("Ort, z. B. Hannover", text: $model.settings.weatherCity)
            Text(model.weather.report.map { "\($0.place): \($0.line)" } ?? (model.weather.message.isEmpty ? "Nur der Ortsname geht an open-meteo.com, ohne Konto." : model.weather.message))
                .font(.caption).foregroundStyle(.secondary)

            Text("Pomodoro").font(.headline)
            Stepper("Fokus: \(Int(model.settings.focusMinutes)) min", value: $model.settings.focusMinutes, in: 1...120)
            Stepper("Pause: \(Int(model.settings.breakMinutes)) min", value: $model.settings.breakMinutes, in: 1...60)
            HStack {
                Button("Fokus starten") { model.startPomodoro(model.settings.focusMinutes) }
                Button("Pause starten") { model.startPomodoro(model.settings.breakMinutes) }
                Button("Stopp") { model.stopPomodoro() }
            }
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Beim Anmelden starten", isOn: $model.startsAtLogin)
            Toggle("Beim Sperren und Zuklappen eine Übersicht auf dem Hub ablegen", isOn: $model.settings.awaySnapshot)
            Text("Ohne Mac kann der Hub nichts aktualisieren. So zeigt er danach deine nächsten Termine, To-dos und das Wetter mit der Uhrzeit des Stands.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Widgets aktualisieren", selection: $model.settings.interval) {
                Text("alle 15 s").tag(15.0)
                Text("jede Minute").tag(60.0)
                Text("alle 5 min").tag(300.0)
                Text("alle 15 min").tag(900.0)
            }.frame(maxWidth: 320)
            Stepper("Meldungen bleiben \(Int(model.settings.messageSeconds)) s", value: $model.settings.messageSeconds, in: 10...600, step: 10)
            Stepper("Höchstens \(model.settings.dailyLimit) Uploads pro Tag", value: $model.settings.dailyLimit, in: 100...5000, step: 100)
            Text("Jede neue Karte wird im Hub gespeichert. Weniger Uploads schonen den Speicher.").font(.caption).foregroundStyle(.secondary)

            Divider()
            Toggle("Tastenkürzel", isOn: $model.settings.hotkeys)
            ForEach(Hotkey.allCases, id: \.rawValue) { Text($0.label).font(.body.monospaced()).foregroundStyle(.secondary) }
            Text("Die Taste am Hub selbst meldet sich nicht am Mac und lässt sich deshalb nicht belegen.").font(.caption).foregroundStyle(.secondary)

            Divider()
            Button("Alles zurücksetzen …", role: .destructive) {
                let alert = NSAlert()
                alert.messageText = "AnkerHubDisplay zurücksetzen?"
                alert.informativeText = "Entfernt Autostart, Einstellungen, eigene To-dos und das Bild dieser App vom Hub. Deine Kalender, Erinnerungen und anderen Hub-Bilder bleiben. Die App wird beendet."
                alert.addButton(withTitle: "Abbrechen")
                alert.addButton(withTitle: "Zurücksetzen")
                if alert.runModal() == .alertSecondButtonReturn { model.resetEverything() }
            }
        }
    }
}

struct MainView: View {
    @ObservedObject var model: Model

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $model.page) { page in
                Label(page.rawValue, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            ScrollView {
                Group {
                    switch model.page ?? .overview {
                    case .overview: OverviewPage(model: model)
                    case .upcoming: UpcomingPage(model: model)
                    case .todos: TodosPage(model: model)
                    case .widgets: WidgetsPage(model: model)
                    case .settings: SettingsPage(model: model)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle((model.page ?? .overview).rawValue)
        }
        .frame(minWidth: 800, minHeight: 560)
        // a Dock icon only while the window is open
        .onAppear { NSApp.setActivationPolicy(.regular) }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }
}
