import Foundation
import IOKit.ps

/// The battery, as macOS reports it.
struct PowerState: Equatable {
    var onAC: Bool
    var percent: Int
    var charging: Bool
}

/// What the notch shows for a moment when you plug in, or when the battery runs low.
struct PowerFlash: Equatable {
    var percent: Int
    var charging: Bool
    var pluggedIn: Bool
}

/// Hears about plugging in and battery changes from macOS (no polling: macOS calls us).
final class PowerMonitor {
    var onChange: (_ new: PowerState, _ old: PowerState) -> Void = { _, _ in }

    private(set) var state: PowerState?
    private var source: CFRunLoopSource?

    init() {
        state = Self.read()
        guard state != nil else { return }  // no battery: nothing to show
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().changed()
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
    }

    deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func changed() {
        guard let new = Self.read() else { return }
        let old = state
        state = new
        if let old, old != new { onChange(new, old) }
    }

    /// The internal battery's charge and whether the Mac is plugged in.
    static func read() -> PowerState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = details[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = details[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : current
            return PowerState(onAC: details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                              percent: min(100, max(0, percent)),
                              charging: details[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }
}
