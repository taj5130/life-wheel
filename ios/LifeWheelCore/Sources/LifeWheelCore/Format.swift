import Foundation

/// Display rules (spec section 3, rule 11).
public enum Format {
    /// JavaScript's Math.round (halves round up, towards +infinity), so -0.05 becomes -0.0 as on the web.
    static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    /// Rounded to one decimal.
    public static func round1(_ v: Double) -> Double { jsRound(v * 10) / 10 }

    /// Area scores: one decimal, trailing ".0" dropped ("6", "5.1"); "–" for nil.
    public static func score(_ v: Double?) -> String {
        guard let v else { return "–" }
        let r = round1(v)
        if r == r.rounded() { return String(Int(r)) }
        return String(format: "%.1f", r)
    }

    /// Overall and history scores: always one decimal ("5.6"); "–" for nil.
    public static func overall(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.1f", round1(v) + 0.0)
    }

    /// A change such as "+0.3" or "−1" (true minus sign), or nil when there is no visible change.
    /// `oneDecimal` keeps a decimal place (used for the overall score).
    public static func change(_ d: Double?, oneDecimal: Bool = false) -> String? {
        guard let d else { return nil }
        let r = round1(d)
        if r == 0 { return nil }
        let body = oneDecimal ? String(format: "%.1f", abs(r)) : score(abs(r))
        return (r > 0 ? "+" : "\u{2212}") + body
    }

    /// "↑", "↓" or "" for an importance change (a parent's moves in fractions; under 0.05 shows nothing).
    public static func importanceArrow(_ change: Double) -> String {
        let r = round1(change)
        return r > 0 ? " ↑" : r < 0 ? " ↓" : ""
    }

    /// An importance: whole for a bottom-level area ("4"), one decimal for a parent ("3.5").
    public static func importance(_ v: Double) -> String { score(v) }
}

/// Calendar dates as "YYYY-MM-DD" strings in the device's local calendar. Never via UTC.
public enum CalendarDate {
    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04ld-%02ld-%02ld", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    public static func today(calendar: Calendar = .current) -> String {
        string(from: Date(), calendar: calendar)
    }

    /// Local noon on that date (noon avoids DST edge cases), or nil for a malformed string.
    public static func date(from s: String, calendar: Calendar = .current) -> Date? {
        let parts = s.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var c = DateComponents()
        c.year = parts[0]
        c.month = parts[1]
        c.day = parts[2]
        c.hour = 12
        return calendar.date(from: c)
    }

    /// Whole days from `from` to `to` (both "YYYY-MM-DD").
    public static func daysBetween(_ from: String, _ to: String, calendar: Calendar = .current) -> Int? {
        guard let a = date(from: from, calendar: calendar), let b = date(from: to, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day
    }

    /// "Oct 28, 2026" in the user's locale.
    public static func display(_ s: String, calendar: Calendar = .current) -> String {
        guard let d = date(from: s, calendar: calendar) else { return s }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: d)
    }

    /// The date `days` from today.
    public static func offset(days: Int, from date: Date = Date(), calendar: Calendar = .current) -> String {
        string(from: calendar.date(byAdding: .day, value: days, to: date) ?? date, calendar: calendar)
    }
}
