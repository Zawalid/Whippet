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

    /// In the details of an item.
    public static func sentence(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        switch age(date, now, calendar) {
        case .today where calendar.isDate(date, inSameDayAs: now): return "Today at " + time
        case .yesterday: return "Yesterday at " + time
        default: return "\(parts.day ?? 1) \(months[(parts.month ?? 1) - 1]) \(parts.year ?? 0)"
        }
    }

    /// How long ago, in a corner of a row.
    static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "now" : minutes < 60 ? "\(minutes) min" : minutes < 24 * 60 ? "\(minutes / 60) h" : "\(minutes / 60 / 24) d"
    }
}
