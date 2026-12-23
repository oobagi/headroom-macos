import Foundation
import UserNotifications

/// Sends one notification when swap reaches the chosen level and stays there.
@MainActor
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: () -> Void = {}
    private var badSamples = 0
    private var lastSent = Date.distantPast
    private let center = UNUserNotificationCenter.current()

    func start() {
        center.delegate = self
        if threshold != nil { center.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }

    private var threshold: Level? {
        switch UserDefaults.standard.string(forKey: HeadroomKey.alerts) {
        case "never": nil
        case "high": .high
        default: .critical
        }
    }

    /// Called every 10 seconds.
    func update(swap: Double, biggest: Group?) {
        guard let threshold, Level(swapGB: swap).rawValue >= threshold.rawValue else {
            badSamples = 0
            return
        }
        badSamples += 1
        guard badSamples == 3, Date().timeIntervalSince(lastSent) > 1800 else { return }
        lastSent = Date()
        // Asks here too, for anyone who turned alerts on after launch.
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = String(format: "Swap is at %.0f GB", swap)
        if let biggest {
            content.body = "\(biggest.name) is using the most memory, \(memoryText(biggest.bytes))."
        }
        center.add(UNNotificationRequest(identifier: "swap", content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { onOpen() }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
