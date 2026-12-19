import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarManager: MenuBarManager!
    private let session = CaffeineSession.shared
    private var screenLockObserver: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // When hosting unit tests, don't touch the menu bar, notifications or power state.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        CaffeineShortcutsProvider.updateAppShortcutParameters()
        menuBarManager = MenuBarManager(session: session)
        session.onExpiry = { NotificationManager.sendExpiryNotification() }
        // Only ask for notification permission once it's useful: the first timed session.
        session.onStart = { duration in
            if duration.seconds != nil { NotificationManager.requestPermission() }
        }
        screenLockObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard UserDefaults.standard.bool(forKey: "deactivateOnLock") else { return }
            self?.session.stop()
        }
        if UserDefaults.standard.bool(forKey: "activateAtLaunch") {
            session.start()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        session.stop()
        return .terminateNow
    }
}
