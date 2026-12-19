import Foundation
import IOKit.pwr_mgt

/// Thin seam over IOKit power assertions so the session logic can be tested
/// without touching the real power manager.
protocol PowerAssertion {
    /// Returns an assertion ID, or nil if macOS refused the assertion.
    func create(type: String, name: String) -> IOPMAssertionID?
    func release(_ id: IOPMAssertionID)
}

struct IOKitPowerAssertion: PowerAssertion {
    func create(type: String, name: String) -> IOPMAssertionID? {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name as CFString,
            &id
        )
        return result == kIOReturnSuccess ? id : nil
    }

    func release(_ id: IOPMAssertionID) {
        IOPMAssertionRelease(id)
    }
}

enum KeepAwakeMode: Equatable {
    /// Display stays on (which also keeps the Mac awake).
    case display
    /// Mac stays awake, but the display may sleep as usual.
    case system

    var assertionType: String {
        switch self {
        case .display: return kIOPMAssertionTypePreventUserIdleDisplaySleep as String
        case .system: return kIOPMAssertionTypePreventUserIdleSystemSleep as String
        }
    }
}

/// Holds the single power assertion that keeps the Mac awake.
/// Use `CaffeineSession` to start and stop; this type only knows about the assertion.
class CaffeineManager: ObservableObject {
    @Published private(set) var isActive = false
    private var assertionID: IOPMAssertionID?
    private let power: PowerAssertion

    /// Changing the mode while active swaps the assertion. The new one is taken before the
    /// old one is released, so there is never a moment with nothing keeping the Mac awake.
    var mode: KeepAwakeMode {
        didSet {
            guard mode != oldValue, isActive, let old = assertionID else { return }
            if let new = power.create(type: mode.assertionType, name: assertionName) {
                assertionID = new
                power.release(old)
            } else {
                mode = oldValue
            }
        }
    }

    private let assertionName = "Caffeine: preventing sleep"

    init(power: PowerAssertion = IOKitPowerAssertion(), mode: KeepAwakeMode = .display) {
        self.power = power
        self.mode = mode
    }

    /// Returns true if sleep prevention is on after the call.
    @discardableResult
    func activate() -> Bool {
        guard !isActive else { return true }
        assertionID = power.create(type: mode.assertionType, name: assertionName)
        isActive = assertionID != nil
        return isActive
    }

    func deactivate() {
        guard isActive, let id = assertionID else { return }
        power.release(id)
        assertionID = nil
        isActive = false
    }
}
