import Foundation

enum SessionDuration: String, CaseIterable, Hashable, Sendable {
    case fifteenMinutes, thirtyMinutes, oneHour, twoHours, fiveHours, indefinite

    var seconds: TimeInterval? {
        switch self {
        case .fifteenMinutes: return 15 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        case .twoHours: return 2 * 60 * 60
        case .fiveHours: return 5 * 60 * 60
        case .indefinite: return nil
        }
    }

    var label: String {
        switch self {
        case .fifteenMinutes: return "15 minutes"
        case .thirtyMinutes: return "30 minutes"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .fiveHours: return "5 hours"
        case .indefinite: return "Indefinitely"
        }
    }
}

class TimerManager: ObservableObject {
    @Published var selectedDuration: SessionDuration
    @Published var remainingSeconds: Int? = nil
    /// Set when the session runs until a clock time the user picked, rather than a preset.
    @Published private(set) var customEndDate: Date?
    var onExpiry: (() -> Void)?

    private var timer: Timer?
    private(set) var endDate: Date?
    let now: () -> Date
    private let defaults: UserDefaults
    static let durationKey = "lastUsedDuration"

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        if let raw = defaults.string(forKey: Self.durationKey),
           let saved = SessionDuration(rawValue: raw) {
            selectedDuration = saved
        } else {
            selectedDuration = .indefinite
        }
    }

    /// Starts a preset duration and remembers it for next time.
    func start(duration: SessionDuration) {
        defaults.set(duration.rawValue, forKey: Self.durationKey)
        selectedDuration = duration
        customEndDate = nil
        run(seconds: duration.seconds)
    }

    /// Runs until a clock time. Doesn't change the remembered preset.
    func start(until date: Date) {
        customEndDate = date
        run(seconds: max(1, date.timeIntervalSince(now())))
    }

    /// Carries on a paused session: `nil` means indefinitely. Keeps the current selection.
    func resume(remaining: TimeInterval?) {
        run(seconds: remaining.map { max(1, $0) })
    }

    /// Seconds left right now, or nil for an indefinite (or stopped) session.
    var remainingInterval: TimeInterval? {
        endDate.map { max(0, $0.timeIntervalSince(now())) }
    }

    private func run(seconds: TimeInterval?) {
        timer?.invalidate()
        timer = nil

        if let seconds {
            // Track the end time rather than counting ticks, so the countdown stays
            // correct across system sleep and stalled run loops.
            endDate = now().addingTimeInterval(seconds)
            remainingSeconds = Int(seconds.rounded(.up))
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                self?.tick()
            }
            // .common keeps the timer firing while menus are being tracked.
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            endDate = nil
            remainingSeconds = nil
        }
    }

    /// The next time the given hour and minute come round: today if still ahead, else tomorrow.
    static func nextOccurrence(hour: Int, minute: Int, after now: Date, calendar: Calendar = .current) -> Date {
        let match = DateComponents(hour: hour, minute: minute, second: 0)
        return calendar.nextDate(after: now, matching: match, matchingPolicy: .nextTime) ?? now
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        remainingSeconds = nil
    }

    /// Called every second by the run loop timer. Internal so tests can drive it.
    func tick() {
        guard let endDate else { return }
        let remaining = Int(endDate.timeIntervalSince(now()).rounded(.up))
        if remaining <= 0 {
            stop()
            onExpiry?()
        } else {
            remainingSeconds = remaining
        }
    }

    /// Compact form for the menu bar: whole minutes above an hour (rounded up, so a
    /// running session never reads "0m"), minutes and seconds below.
    var menuBarRemaining: String? {
        guard let secs = remainingSeconds else { return nil }
        if secs > 3600 {
            let minutes = (secs + 59) / 60
            return String(format: "%dh %02dm", minutes / 60, minutes % 60)
        }
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    /// Spoken form for VoiceOver and tooltips, e.g. "1 hour 5 minutes".
    var spokenRemaining: String? {
        guard let secs = remainingSeconds else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = secs >= 60 ? [.hour, .minute] : [.second]
        let rounded = secs >= 60 ? ((secs + 59) / 60) * 60 : secs
        return formatter.string(from: TimeInterval(rounded))
    }

    var formattedRemaining: String? {
        guard let secs = remainingSeconds else { return nil }
        let h = secs / 3600
        let m = (secs % 3600) / 60
        let s = secs % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%d:%02d", m, s)
        }
    }
}
