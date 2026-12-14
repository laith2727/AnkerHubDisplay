// Global keyboard shortcuts (Carbon), no Accessibility permission needed.
import Carbon.HIToolbox

enum Hotkey: UInt32, CaseIterable {
    case next = 1, todos, done, pomodoro, upcoming

    var keyCode: Int {
        switch self {
        case .next: return kVK_ANSI_N
        case .todos: return kVK_ANSI_T
        case .done: return kVK_ANSI_D
        case .pomodoro: return kVK_ANSI_P
        case .upcoming: return kVK_ANSI_K
        }
    }
    var label: String {
        switch self {
        case .next: return "⌃⌥⌘N  Nächstes Widget"
        case .todos: return "⌃⌥⌘T  To-dos anzeigen"
        case .done: return "⌃⌥⌘D  Oberstes To-do abhaken"
        case .pomodoro: return "⌃⌥⌘P  Pomodoro starten oder stoppen"
        case .upcoming: return "⌃⌥⌘K  Anstehendes anzeigen"
        }
    }
}

private var hotkeyAction: ((Hotkey) -> Void)?

final class Hotkeys {
    private var refs: [EventHotKeyRef] = []

    init(_ action: @escaping (Hotkey) -> Void) {
        hotkeyAction = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let key = Hotkey(rawValue: id.id) { hotkeyAction?(key) }
            return noErr
        }, 1, &type, nil, nil)
    }

    var enabled = false {
        didSet {
            refs.forEach { UnregisterEventHotKey($0) }
            refs = []
            guard enabled else { return }
            for key in Hotkey.allCases {
                var ref: EventHotKeyRef?
                RegisterEventHotKey(UInt32(key.keyCode), UInt32(controlKey | optionKey | cmdKey),
                                    EventHotKeyID(signature: 0x414E4B52, id: key.rawValue), GetApplicationEventTarget(), 0, &ref)
                if let ref { refs.append(ref) }
            }
        }
    }
}
