import Foundation

/// How times are written, in the status command and on screen.
public struct TimeText: Sendable {
    public var calendar: Calendar
    public var locale: Locale

    public init(calendar: Calendar = .current, locale: Locale = .current) {
        self.calendar = calendar
        self.locale = locale
    }

    /// Such as "48 min" or "1 h 36 min". Whole minutes, never rounded up.
    public static func duration(_ seconds: TimeInterval) -> String {
        // A damaged date can be further away than a whole number can say.
        let longest: TimeInterval = 1_000_000 * 3_600
        let minutes = Int(max(0, min(longest, seconds)) / 60)
        if minutes == 0 { return "under 1 min" }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// Such as "18:40" today, "Thu 09:00" this week and "2 Jan" after that.
    public func moment(_ date: Date, now: Date) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if calendar.isDate(date, inSameDayAs: now) {
            style = style.hour().minute()
        } else if abs(date.timeIntervalSince(now)) < 6 * 24 * 3_600 {
            style = style.weekday(.abbreviated).hour().minute()
        } else {
            style = style.day().month(.abbreviated)
        }
        return date.formatted(style)
    }
}
