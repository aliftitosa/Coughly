import Foundation
import UserNotifications

/// Notifikasi harian di jam tidur untuk mengingatkan mulai monitoring.
enum BedtimeReminderService {

    private static let identifier = "coughly.bedtime-reminder"

    static func schedule(atMinutes minutes: Int) async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content   = UNMutableNotificationContent()
        content.title = "Time to start Coughly"
        content.body  = "Tap to start monitoring your cough tonight."
        content.sound = .default

        var components    = DateComponents()
        components.hour   = minutes / 60
        components.minute = minutes % 60

        let request = UNNotificationRequest(
            identifier : identifier,
            content    : content,
            trigger    : UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        )

        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        try? await center.add(request)
    }

    static func cancel() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
