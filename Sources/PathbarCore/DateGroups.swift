import Foundation

/// Dates in a few words. The app speaks English, whatever language the Mac is in.
public enum DateGroups {
    /// Days before today that still count as this week.
    static let week = 6
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    private enum Age: Int { case today, yesterday, week, earlier }

    private static func age(_ date: Date, _ now: Date, _ calendar: Calendar) -> Age {
        let today = calendar.startOfDay(for: now)
        // A date still to come is a clock that was wrong. Such a file belongs with the newest.
        if date >= today { return .today }
        if let start = calendar.date(byAdding: .day, value: -1, to: today), date >= start { return .yesterday }
        if let start = calendar.date(byAdding: .day, value: -week, to: today), date >= start { return .week }
        return .earlier
    }

    /// `rows` come newest first.
    static func sections(_ rows: [LauncherRow], now: Date, calendar: Calendar) -> [LauncherList.Section] {
        var groups: [Age: [LauncherRow]] = [:]
        for row in rows { groups[age(row.date ?? .distantPast, now, calendar), default: []].append(row) }
        return zip([Age.today, .yesterday, .week, .earlier], ["Today", "Yesterday", "This week", "Earlier"]).compactMap { age, title in
            groups[age].map { LauncherList.Section(title, $0) }
        }
    }

    /// At the end of a row.
    public static func label(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: date)
        func two(_ number: Int?) -> String { String(format: "%02d", number ?? 0) }
        let time = "\(two(parts.hour)):\(two(parts.minute))"
        switch date > now ? .earlier : age(date, now, calendar) {
        case .today: return time
        case .yesterday: return "Yesterday " + time
        case .week: return days[(parts.weekday ?? 1) - 1] + " " + time
        case .earlier:
            let day = "\(parts.day ?? 1) \(months[(parts.month ?? 1) - 1].prefix(3))"
            return parts.year == calendar.component(.year, from: now) ? day : day + " \(parts.year ?? 0)"
        }
    }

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
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = "\(parts.day ?? 1) \(months[(parts.month ?? 1) - 1])"
        return parts.year == calendar.component(.year, from: now) ? day : day + " \(parts.year ?? 0)"
    }
}
