// Lets the app act just before the Mac sleeps (lid closed): sleep waits until release() is called, at most 20 s.
import Foundation
import IOKit.pwr_mgt

final class SleepGuard {
    private var root: io_connect_t = 0
    private var notifier: io_object_t = 0
    private var port: IONotificationPortRef?
    private var pending: Int?
    private let onSleep: () -> Void

    /// `onSleep` runs on the main thread and must call `release()` once it is done.
    init(onSleep: @escaping () -> Void) {
        self.onSleep = onSleep
        // the kIOMessage constants are macros that Swift cannot import: 0xe0000270 = can sleep?, 0xe0000280 = will sleep
        let callback: IOServiceInterestCallback = { refcon, _, message, argument in
            guard let refcon else { return }
            let me = Unmanaged<SleepGuard>.fromOpaque(refcon).takeUnretainedValue()
            let id = Int(bitPattern: argument)
            if message == 0xE000_0270 { IOAllowPowerChange(me.root, id) }
            if message == 0xE000_0280 {
                me.pending = id
                me.onSleep()
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { me.release(id) }
            }
        }
        root = IORegisterForSystemPower(Unmanaged.passUnretained(self).toOpaque(), &port, callback, &notifier)
        if root != 0, let port {
            CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .commonModes)
        }
    }

    var waiting: Bool { pending != nil }

    /// Lets the Mac go to sleep. `id` only releases the sleep it belongs to (the 20 s timer of an earlier sleep must not).
    func release(_ id: Int? = nil) {
        guard let current = pending, id == nil || id == current else { return }
        pending = nil
        IOAllowPowerChange(root, current)
    }
}
