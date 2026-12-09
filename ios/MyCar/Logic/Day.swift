import Foundation

/// Calendar days are stored as midnight UTC, the same convention the web app uses.
/// Always reading them back in UTC keeps the day stable regardless of the device's timezone.
enum Day {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "ja_JP")
        return calendar
    }()

    static func normalize(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// The device's current calendar day.
    static func today(now: Date = .now, timeZone: TimeZone = .current) -> Date {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        return calendar.date(from: local.dateComponents([.year, .month, .day], from: now))!
    }

    static func year(_ date: Date) -> Int { calendar.component(.year, from: date) }

    static func format(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year!)/\(c.month!)/\(c.day!)"
    }

    /// Matches JavaScript's `setMonth`: a day past the end of the target month spills into
    /// the next one (Aug 31 + 6 months = Mar 3), whereas Calendar would clamp to Feb 28.
    static func addMonths(_ months: Int, to date: Date) -> Date {
        let dayOffset = calendar.component(.day, from: date) - 1
        let startOfMonth = calendar.dateInterval(of: .month, for: date)!.start
        let timeOfDay = date.timeIntervalSince(calendar.startOfDay(for: date))
        return calendar.date(byAdding: .month, value: months, to: startOfMonth)!
            .addingTimeInterval(Double(dayOffset) * 86_400 + timeOfDay)
    }
}

extension Int {
    var grouped: String { formatted(.number.grouping(.automatic).locale(Locale(identifier: "ja_JP"))) }
}
