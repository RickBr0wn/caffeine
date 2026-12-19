import Foundation
import IOKit.ps

struct BatteryState: Equatable {
    let onBattery: Bool
    let percent: Int
}

/// Decides when the battery guard should turn Caffeine off.
/// It fires once, on the change into "low" (on battery and at or below the threshold),
/// so a session the user starts while already low is left alone.
struct BatteryGuard {
    static let threshold = 20
    private(set) var isLow = false

    init(initial: BatteryState?) {
        isLow = initial.map(Self.isLow) ?? false
    }

    static func isLow(_ state: BatteryState) -> Bool {
        state.onBattery && state.percent <= threshold
    }

    /// Returns true if this update is the moment the battery became low.
    mutating func update(_ state: BatteryState) -> Bool {
        let low = Self.isLow(state)
        defer { isLow = low }
        return low && !isLow
    }
}

/// Watches the internal battery and reports every power source change.
final class BatteryMonitor {
    var onChange: ((BatteryState) -> Void)?
    private var runLoopSource: CFRunLoopSource?

    /// The internal battery's state, or nil on Macs without one.
    static func current() -> BatteryState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
            return BatteryState(
                onBattery: providing == kIOPSBatteryPowerValue,
                percent: Int((Double(current) / Double(max) * 100).rounded())
            )
        }
        return nil
    }

    static var hasBattery: Bool { current() != nil }

    func start() {
        guard runLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            if let state = BatteryMonitor.current() { monitor.onChange?(state) }
        }
        guard let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        runLoopSource = source
    }

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        }
    }
}
