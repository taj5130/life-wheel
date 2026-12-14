import Foundation

/// The periods offered for "do it every", in days, and how to say them.
enum FadingLength {
    static let choices = [1, 2, 3, 4, 5, 7, 10, 14, 21, 30, 60, 90, 180, 365]

    static func nearest(_ days: Double) -> Int {
        choices.min { abs(Double($0) - days) < abs(Double($1) - days) } ?? 14
    }

    /// "3 days", "2 weeks", "1 month", "1 year".
    static func title(_ days: Double) -> String {
        let d = Int(days.rounded())
        switch d {
        case 365...: return plural(d / 365, "year")
        case 30...: return d % 30 == 0 ? plural(d / 30, "month") : plural(Int((Double(d) / 7).rounded()), "week")
        case 7... where d % 7 == 0: return plural(d / 7, "week")
        default: return d == 1 ? "day" : plural(d, "day")
        }
    }

    /// "every 6 days", "every 2 weeks".
    static func every(_ days: Double) -> String {
        let d = max(1, Int(days.rounded()))
        if d == 1 { return "every day" }
        if d >= 14, d % 7 == 0 || d >= 28 { return "every " + plural(Int((Double(d) / 7).rounded()), "week") }
        return "every \(d) days"
    }

    /// "9:00 PM" (in the phone's own format) for minutes after midnight.
    static func time(_ minute: Int) -> String {
        let cal = Calendar.current
        let d = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }

    /// " by 9:00 PM", or "" without a time.
    static func by(_ minute: Int?) -> String {
        minute.map { " by " + time($0) } ?? ""
    }

    private static func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s")" }
}
