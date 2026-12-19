import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarManager: MenuBarManager!
    private let session = CaffeineSession.shared
    private var screenLockObserver: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // When hosting unit tests, don't touch the menu bar, notifications or power state.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        CaffeineShortcutsProvider.updateAppShortcutParameters()
        NotificationManager.requestPermission()
        menuBarManager = MenuBarManager(session: session)
        session.onExpiry = { NotificationManager.sendExpiryNotification() }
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
