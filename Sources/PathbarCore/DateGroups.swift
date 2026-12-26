import Foundation

/// Dates in a few words. The app speaks English, whatever language the Mac is in.
public enum DateGroups {
    private static let locale = Locale(identifier: "en_GB")

    /// How long ago, for the facts under a preview.
    public static func phrase(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds >= 0, calendar.isDate(date, inSameDayAs: now) || seconds < 3600 {
            let minutes = Int(seconds / 60)
            if minutes < 2 { return "just now" }
            if minutes < 60 { return "\(minutes) minutes ago" }
            return minutes < 120 ? "1 hour ago" : "\(minutes / 60) hours ago"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "yesterday" }
        let isThisYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return written(date, isThisYear ? "d MMMM" : "d MMMM y", calendar)
    }

    static func written(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        (formatter.locale, formatter.calendar, formatter.timeZone, formatter.dateFormat) = (locale, calendar, calendar.timeZone, format)
        return formatter.string(from: date)
    }
}
