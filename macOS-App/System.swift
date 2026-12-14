// CPU, RAM and network figures from public macOS APIs.
import Darwin
import Foundation

struct SystemStats {
    private var lastTicks: (busy: Double, total: Double) = (0, 0)
    private var lastBytes: (rx: UInt64, tx: UInt64, at: Date)?

    mutating func sample() -> (cpu: Double, ram: Double, rx: Double, tx: Double) {
        var cpu = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &cpu) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        let t = cpu.cpu_ticks // user, system, idle, nice
        let busy = Double(t.0) + Double(t.1) + Double(t.3), total = busy + Double(t.2)
        let load = total > lastTicks.total ? (busy - lastTicks.busy) / (total - lastTicks.total) : 0
        lastTicks = (busy, total)

        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        var page: vm_size_t = 0
        host_page_size(mach_host_self(), &page)
        let used = Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
        let ram = used * Double(page) / Double(ProcessInfo.processInfo.physicalMemory)

        // Sum over en* interfaces; the 32 bit counters wrap, so negative differences count as zero.
        var rx: UInt64 = 0, tx: UInt64 = 0
        var list: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) == 0 {
            var p = list
            while let i = p?.pointee {
                if i.ifa_addr.pointee.sa_family == UInt8(AF_LINK), String(cString: i.ifa_name).hasPrefix("en"),
                   let d = i.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                    rx += UInt64(d.ifi_ibytes)
                    tx += UInt64(d.ifi_obytes)
                }
                p = i.ifa_next
            }
            freeifaddrs(list)
        }
        let now = Date()
        var rxRate = 0.0, txRate = 0.0
        if let last = lastBytes {
            let dt = max(now.timeIntervalSince(last.at), 0.1)
            rxRate = rx >= last.rx ? Double(rx - last.rx) / dt : 0
            txRate = tx >= last.tx ? Double(tx - last.tx) / dt : 0
        }
        lastBytes = (rx, tx, now)
        return (load, ram, rxRate, txRate)
    }
}
