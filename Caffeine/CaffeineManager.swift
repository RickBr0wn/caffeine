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

/// Holds the single power assertion that keeps the Mac awake.
/// Use `CaffeineSession` to start and stop; this type only knows about the assertion.
class CaffeineManager: ObservableObject {
    @Published private(set) var isActive = false
    private var assertionID: IOPMAssertionID?
    private let power: PowerAssertion

    init(power: PowerAssertion = IOKitPowerAssertion()) {
        self.power = power
    }

    /// Returns true if sleep prevention is on after the call.
    @discardableResult
    func activate() -> Bool {
        guard !isActive else { return true }
        assertionID = power.create(
            type: kIOPMAssertionTypePreventUserIdleDisplaySleep as String,
            name: "Caffeine: preventing sleep"
        )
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
