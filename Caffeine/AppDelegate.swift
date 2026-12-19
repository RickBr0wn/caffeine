import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    static let pauseOnLockKey = "deactivateOnLock"
    static let batteryGuardKey = "batteryGuard"

    private var menuBarManager: MenuBarManager!
    private let session = CaffeineSession.shared
    private var lockObservers: [Any] = []
    private let batteryMonitor = BatteryMonitor()
    private var batteryGuard = BatteryGuard(initial: BatteryMonitor.current())

    /// Defaults for settings the user hasn't touched. A value they've chosen always wins.
    static func registerDefaults(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [batteryGuardKey: true])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.registerDefaults()
        // When hosting unit tests, don't touch the menu bar, notifications or power state.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        CaffeineShortcutsProvider.updateAppShortcutParameters()
        menuBarManager = MenuBarManager(session: session)
        session.onExpiry = { NotificationManager.sendExpiryNotification() }
        // Only ask for notification permission once it's useful: the first timed session.
        session.onStart = { duration in
            if duration != .indefinite { NotificationManager.requestPermission() }
        }
        observeScreenLock()
        observeBattery()
        if UserDefaults.standard.bool(forKey: "activateAtLaunch") {
            session.start()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        session.stop()
        return .terminateNow
    }

    /// With "Pause while locked" on, the session pauses on lock and carries on, with the
    /// time it had left, on unlock.
    private func observeScreenLock() {
        let center = DistributedNotificationCenter.default()
        lockObservers.append(center.addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            guard UserDefaults.standard.bool(forKey: Self.pauseOnLockKey) else { return }
            self?.session.pause()
        })
        lockObservers.append(center.addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.session.resume()
        })
    }

    private func observeBattery() {
        batteryMonitor.onChange = { [weak self] state in
            guard let self else { return }
            // Always update, so the guard knows the battery's history even while switched off.
            let becameLow = self.batteryGuard.update(state)
            guard becameLow,
                  UserDefaults.standard.bool(forKey: Self.batteryGuardKey),
                  self.session.isActive || self.session.isPaused
            else { return }
            self.session.stop()
            NotificationManager.sendBatteryNotification(percent: state.percent)
        }
        batteryMonitor.start()
    }
}
