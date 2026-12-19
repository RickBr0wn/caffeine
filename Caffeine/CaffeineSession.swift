import Foundation

/// The one place that starts and stops a Caffeine session.
/// A session is the power assertion plus its countdown: they must always change together,
/// so callers (menu, status item, intents, lock observer) go through here and never
/// touch `CaffeineManager` or `TimerManager` directly.
final class CaffeineSession {
    static let shared = CaffeineSession()

    let caffeine: CaffeineManager
    let timer: TimerManager
    /// Called when a timed session runs out, after the session has stopped.
    var onExpiry: (() -> Void)?
    /// Called after a session starts, with the duration it is running for.
    var onStart: ((SessionDuration) -> Void)?

    init(caffeine: CaffeineManager = CaffeineManager(), timer: TimerManager = TimerManager()) {
        self.caffeine = caffeine
        self.timer = timer
        timer.onExpiry = { [weak self] in
            self?.caffeine.deactivate()
            self?.onExpiry?()
        }
    }

    var isActive: Bool { caffeine.isActive }

    /// Starts (or restarts) a session. With no duration, uses the last one picked.
    /// Returns false if macOS refused the power assertion.
    @discardableResult
    func start(_ duration: SessionDuration? = nil) -> Bool {
        guard caffeine.activate() else { return false }
        let duration = duration ?? timer.selectedDuration
        timer.start(duration: duration)
        onStart?(duration)
        return true
    }

    func stop() {
        timer.stop()
        caffeine.deactivate()
    }

    func toggle() {
        if isActive { stop() } else { start() }
    }
}
