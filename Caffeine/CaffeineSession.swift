import Foundation

/// The one place that starts and stops a Caffeine session.
/// A session is the power assertion plus its countdown: they must always change together,
/// so callers (menu, status item, intents, lock and battery observers) go through here and
/// never touch `CaffeineManager` or `TimerManager` directly.
final class CaffeineSession {
    static let shared = CaffeineSession()
    static let allowDisplaySleepKey = "allowDisplaySleep"

    let caffeine: CaffeineManager
    let timer: TimerManager
    private let defaults: UserDefaults
    /// Called when a timed session runs out, after the session has stopped.
    var onExpiry: (() -> Void)?
    /// Called after a session starts, with the duration it is running for
    /// (nil when running until a clock time).
    var onStart: ((SessionDuration?) -> Void)?

    /// What a paused session had left: `.some(nil)` means it was indefinite.
    private var pausedRemaining: TimeInterval??

    init(
        caffeine: CaffeineManager = CaffeineManager(),
        timer: TimerManager = TimerManager(),
        defaults: UserDefaults = .standard
    ) {
        self.caffeine = caffeine
        self.timer = timer
        self.defaults = defaults
        caffeine.mode = defaults.bool(forKey: Self.allowDisplaySleepKey) ? .system : .display
        timer.onExpiry = { [weak self] in
            self?.caffeine.deactivate()
            self?.onExpiry?()
        }
    }

    var isActive: Bool { caffeine.isActive }
    var isPaused: Bool { pausedRemaining != nil }

    /// When on, keeps the Mac awake but lets the display sleep. Applies straight away.
    var allowDisplaySleep: Bool {
        get { caffeine.mode == .system }
        set {
            caffeine.mode = newValue ? .system : .display
            defaults.set(caffeine.mode == .system, forKey: Self.allowDisplaySleepKey)
        }
    }

    /// Starts (or restarts) a session. With no duration, uses the last one picked.
    /// Returns false if macOS refused the power assertion.
    @discardableResult
    func start(_ duration: SessionDuration? = nil) -> Bool {
        pausedRemaining = nil
        guard caffeine.activate() else { return false }
        let duration = duration ?? timer.selectedDuration
        timer.start(duration: duration)
        onStart?(duration)
        return true
    }

    /// Runs until a clock time, such as 17:30.
    @discardableResult
    func start(until date: Date) -> Bool {
        pausedRemaining = nil
        guard caffeine.activate() else { return false }
        timer.start(until: date)
        onStart?(nil)
        return true
    }

    func stop() {
        pausedRemaining = nil
        timer.stop()
        caffeine.deactivate()
    }

    func toggle() {
        if isActive { stop() } else { start() }
    }

    /// Releases the assertion but remembers what was left, for `resume()`.
    func pause() {
        guard isActive else { return }
        let remaining = timer.remainingInterval
        timer.stop()
        caffeine.deactivate()
        pausedRemaining = .some(remaining)
    }

    /// Carries on a paused session with the time it had left. Does nothing if not paused.
    func resume() {
        guard let remaining = pausedRemaining else { return }
        pausedRemaining = nil
        guard caffeine.activate() else { return }
        timer.resume(remaining: remaining)
    }
}
