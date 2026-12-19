import Foundation
import IOKit.pwr_mgt

class CaffeineManager: ObservableObject {
    static let shared = CaffeineManager()
    @Published var isActive = false
    private var assertionID: IOPMAssertionID = 0

    /// Returns true if sleep prevention is on after the call.
    @discardableResult
    func activate() -> Bool {
        guard !isActive else { return true }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Caffeine: preventing sleep" as CFString,
            &assertionID
        )
        isActive = (result == kIOReturnSuccess)
        return isActive
    }

    func deactivate() {
        guard isActive else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        isActive = false
    }

    func toggle() {
        if isActive { deactivate() } else { activate() }
    }
}
