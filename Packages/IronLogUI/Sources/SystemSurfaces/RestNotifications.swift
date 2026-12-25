import Domain
import Foundation
import UserNotifications

/// Alerts at the end of a rest with a local notification. Without permission it does nothing,
/// and the timer in the app still works.
public final class RestNotifications: NSObject, RestAlerting, UNUserNotificationCenterDelegate {
    private static let identifier = "rest-over"

    /// Shows the alert even while the app is open. Create one at launch and keep it for the life of the app.
    public override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    public func schedule(_ rest: RestTimer) async {
        let center = UNUserNotificationCenter.current()
        // Asked at the first rest, when the reason is obvious. Later calls return the saved answer.
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
        // Measured after the permission prompt, which can take a while to answer.
        let seconds = rest.endsAt.timeIntervalSinceNow
        guard seconds > 0 else { return await cancel() }

        let content = UNMutableNotificationContent()
        content.title = "Rest over"
        content.body = "Time for your next set."
        content.sound = .default
        // Reusing the identifier replaces the earlier alert.
        try? await center.add(UNNotificationRequest(
            identifier: Self.identifier, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
    }

    public func cancel() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
