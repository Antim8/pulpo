import Foundation

/// Tells whether the Mac has processor time to spare. Needs no permission.
/// shortcut: does not see a busy graphics chip, add it if games or renders in a window stutter
struct Load {
    private(set) var isHigh = false
    private var level = 0.0, last: (busy: UInt32, all: UInt32)?

    /// Call about once a second.
    mutating func measure() {
        var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return }
        let (user, system, idle, nice) = info.cpu_ticks, busy = user &+ system &+ nice, now = (busy: busy, all: busy &+ idle)
        defer { last = now }
        guard let last, now.all != last.all else { return }
        add(Double(now.busy &- last.busy) / Double(now.all &- last.all), isHot: ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
    }

    /// Short peaks do not count, and it takes longer to trust the calm than to notice the load.
    mutating func add(_ busy: Double, isHot: Bool) {
        level += (busy - level) * (busy > level ? 0.15 : 0.05)
        isHigh = isHot || level > (isHigh ? 0.6 : 0.85)
    }
}
