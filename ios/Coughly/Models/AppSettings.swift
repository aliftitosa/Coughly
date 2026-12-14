import Foundation

/// Kunci & nilai default untuk @AppStorage.
/// Jam disimpan sebagai menit sejak 00:00 (misal 22:30 → 1350).
/// Nilai -1 berarti user belum mengatur jamnya.
enum AppSettings {

    enum Keys {
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let sleepTimeMinutes       = "sleepTimeMinutes"
        static let wakeTimeMinutes        = "wakeTimeMinutes"
    }

    static let notSet              = -1
    static let defaultSleepMinutes = 22 * 60  // 22:00
    static let defaultWakeMinutes  = 6 * 60   // 06:00

    static func date(fromMinutes minutes: Int, calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: minutes, to: startOfDay) ?? startOfDay
    }

    static func minutes(from date: Date, calendar: Calendar = .current) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}
