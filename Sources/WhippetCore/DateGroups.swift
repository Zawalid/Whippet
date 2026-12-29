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

    /// Only the day, where the time says nothing.
    public static func day(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        switch age(date, now, calendar) {
        case .today where calendar.isDate(date, inSameDayAs: now): return "Today"
        case .yesterday: return "Yesterday"
        default:
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            let day = "\(parts.day ?? 1) \(months[(parts.month ?? 1) - 1])"
            return parts.year == calendar.component(.year, from: now) ? day : day + " \(parts.year ?? 0)"
        }
    }

    /// "15 November", with the year when that is another one.
    public static func date(_ date: Date, showsYear: Bool, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.day ?? 1) \(months[(parts.month ?? 1) - 1])" + (showsYear ? " \(parts.year ?? 0)" : "")
    }

    /// "15 November at 22:43"
    public static func moment(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return day(date, now: now, calendar: calendar) + String(format: " at %02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "November", with the year when that is another one.
    static func month(_ date: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date), name = months[(parts.month ?? 1) - 1]
        return parts.year == calendar.component(.year, from: now) ? name : "\(name) \(parts.year ?? 0)"
    }

    /// How long ago, in a sentence.
    public static func past(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        func many(_ count: Int, _ unit: String) -> String { "\(count) \(unit)\(count == 1 ? "" : "s") ago" }
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch age(date, now, calendar) {
        case _ where minutes < 0: return sentence(date, now: now, calendar: calendar)
        case _ where minutes < 1: return "Just now"
        case _ where minutes < 60: return many(minutes, "minute")
        case .today: return many(minutes / 60, "hour")
        // Late at night, what was done two hours ago was not yesterday.
        case .yesterday where minutes < 6 * 60: return many(minutes / 60, "hour")
        case .yesterday: return "Yesterday"
        case .week: return many(calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0, "day")
        case .earlier: return sentence(date, now: now, calendar: calendar)
        }
    }

    /// How long ago, in a corner of a row.
    static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "now" : minutes < 60 ? "\(minutes) min" : minutes < 24 * 60 ? "\(minutes / 60) h" : "\(minutes / 60 / 24) d"
    }
}
