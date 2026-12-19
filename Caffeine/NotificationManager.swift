import UserNotifications

enum NotificationManager {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func sendExpiryNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Caffeine session ended"
        content.body = "Your timed session has expired. Your Mac can now sleep normally."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "caffeine.expiry",
            content: content,
            trigger: nil
        )
        deliver(request)
    }

    static func sendBatteryNotification(percent: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Caffeine turned off"
        content.body = "Your battery is at \(percent)%, so your Mac can sleep normally again."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "caffeine.battery",
            content: content,
            trigger: nil
        )
        deliver(request)
    }

    /// Asks for permission if it hasn't been decided yet (the battery guard can fire before
    /// any timed session has asked), then shows the notification if allowed.
    private static func deliver(_ request: UNNotificationRequest) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.add(request)
        }
    }
}
