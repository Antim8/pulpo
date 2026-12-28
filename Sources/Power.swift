import Foundation
import IOKit.ps

/// Reports the battery level in percent and whether the charger is connected. Needs no permission.
/// Never calls back on a Mac without a battery.
final class Power {
    private let changed: (Int, Bool) -> Void
    private var source: CFRunLoopSource?

    init(changed: @escaping (Int, Bool) -> Void) {
        self.changed = changed
        let me = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ Unmanaged<Power>.fromOpaque($0!).takeUnretainedValue().report() }, me)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        report()
    }

    deinit { if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) } }

    private func report() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for item in list {
            guard let source = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let level = source[kIOPSCurrentCapacityKey] as? Int else { continue }
            changed(level, source[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
    }
}
