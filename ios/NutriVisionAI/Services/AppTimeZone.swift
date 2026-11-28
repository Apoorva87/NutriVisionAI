import Foundation

/// Centralized timezone used for all date display, grouping, and queries.
/// Reads from UserDefaults; falls back to the device's current timezone.
enum AppTimeZone {
    private static let key = "app_timezone_identifier"

    /// The active timezone (user-selected or device default).
    static var current: TimeZone {
        if let id = UserDefaults.standard.string(forKey: key),
           let tz = TimeZone(identifier: id) {
            return tz
        }
        return .current
    }

    /// Whether the user has manually overridden the timezone.
    static var isManual: Bool {
        UserDefaults.standard.string(forKey: key) != nil
    }

    /// Set a manual timezone override. Pass `nil` to revert to auto (device).
    static func set(_ identifier: String?) {
        if let identifier {
            UserDefaults.standard.set(identifier, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: - Helpers

    /// Today's date string ("yyyy-MM-dd") in the app timezone.
    static func todayString() -> String {
        formatDate(Date())
    }

    /// Convert a meal timestamp to a local date string ("yyyy-MM-dd").
    static func localDateString(from timestamp: String) -> String {
        guard let date = parseTimestamp(timestamp) else {
            return String(timestamp.prefix(10))
        }
        return formatDate(date)
    }

    /// Format a Date to "yyyy-MM-dd" in the app timezone.
    static func formatDate(_ date: Date) -> String {
        fixedFormatter("yyyy-MM-dd").string(from: date)
    }

    /// Parse a "yyyy-MM-dd" day string as midnight in the app timezone.
    static func parseDay(_ day: String) -> Date? {
        fixedFormatter("yyyy-MM-dd").date(from: day)
    }

    /// Parse a meal `created_at`. Accepts ISO 8601 with fractional seconds,
    /// ISO 8601 with "Z" or an offset (LocalMealStore), and the server's naive
    /// "yyyy-MM-dd'T'HH:mm:ss", which is read in the app timezone.
    static func parseTimestamp(_ timestamp: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: timestamp) { return date }
        if let date = ISO8601DateFormatter().date(from: timestamp) { return date }
        return fixedFormatter("yyyy-MM-dd'T'HH:mm:ss").date(from: timestamp)
    }

    /// Short local time ("6:04 PM") for a meal `created_at`, or nil if unparseable.
    static func timeString(from timestamp: String) -> String? {
        guard let date = parseTimestamp(timestamp) else { return nil }
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        fmt.timeZone = current
        return fmt.string(from: date)
    }

    /// Fixed-format formatter: POSIX locale + Gregorian calendar so SQL-style
    /// dates stay "2026-11-27" on Buddhist/Japanese-calendar devices.
    private static func fixedFormatter(_ format: String) -> DateFormatter {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = current
        fmt.dateFormat = format
        return fmt
    }

    /// Current hour (0-23) in the app timezone.
    static func currentHour() -> Int {
        var cal = Calendar.current
        cal.timeZone = current
        return cal.component(.hour, from: Date())
    }

    /// UTC offset string for SQLite queries (e.g., "+05:30" or "-07:00").
    static func sqliteOffsetModifier() -> String {
        let seconds = current.secondsFromGMT()
        let h = abs(seconds) / 3600
        let m = (abs(seconds) % 3600) / 60
        let sign = seconds >= 0 ? "+" : "-"
        return String(format: "%@%02d:%02d", sign, h, m)
    }
}
