import Foundation

/// What kind of area it is.
public enum AreaKind: String, Codable, Sendable, CaseIterable {
    /// Rated in each check-in, as it is.
    case score
    /// Something you do now and then (dusting, a haircut) that is at its best right after and
    /// wears off: "Did it" sets it to 10, and it fades to 0 over `Area.everyDays`.
    case fading
    /// Something you practise (an instrument, a language): you rate how good you are in each
    /// check-in, as for `score`, and it also has a "keeping up" value that works like `fading`:
    /// 10 when you practise, fading once it is overdue. Its score is the skill; keeping up shows
    /// beside it and, through `Fading.urgency`, pushes it up the focus list as it comes due.
    case practice

    /// Has "Did it", a period and a due date.
    public var isRepeating: Bool { self != .score }
}

/// How a fading area stands at a moment and over a stretch of time.
///
/// You say how often it needs doing (`Area.everyDays`). It stays at 10 for that long after you do
/// it; once it is overdue it fades, slowly at first, to 0 when it is a whole period late.
public enum Fading {
    /// The usual period for a new fading area, in days.
    public static let defaultEvery: Double = 7

    /// The value `days` after doing it, for something to do every `every` days.
    public static func value(daysSince days: Double, every: Double) -> Double {
        guard every > 0, days > every else { return 10 }
        let late = (days - every) / every
        return late >= 1 ? 0 : 10 * (1 - late * late)
    }

    /// The value at `date` for something last done at `last` and due at `due`: 10 until it is
    /// due, then fading to 0 over `fade` more days.
    public static func value(at date: Date, last: Date, due: Date, fade: Double) -> Double {
        guard fade > 0, date > due else { return 10 }
        let late = date.timeIntervalSince(due) / (fade * 86_400)
        return late >= 1 ? 0 : 10 * (1 - late * late)
    }

    /// When it is next due after doing it at `last`. With a time of day (`Area.dueMinute`), by
    /// that time `everyDays` calendar days after the day it was done ("every day by 9 pm": done
    /// any time Monday, due 9 pm Tuesday); otherwise exactly `everyDays` later.
    public static func due(after last: Date, _ area: Area, calendar: Calendar = .current) -> Date {
        guard let minute = area.dueMinute else { return last.addingTimeInterval(area.everyDays * 86_400) }
        let days = max(1, Int(area.everyDays.rounded()))
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: last)) ?? last
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
            ?? day.addingTimeInterval(Double(minute) * 60)
    }

    private static func value(_ area: Area, last: Date, at date: Date) -> Double {
        value(at: date, last: last, due: due(after: last, area), fade: area.fadeDays ?? area.everyDays)
    }

    /// Right now: from the last time it was done; nil if it has never been done.
    public static func now(_ area: Area, at date: Date = Date()) -> Double? {
        guard let last = area.doneAt.filter({ $0 <= date }).max() else { return nil }
        return value(area, last: last, at: date)
    }

    /// The average value over the last `days` days, from the first time it was done if that is
    /// later (before it, there is nothing to go on). Nil if it has never been done.
    public static func average(_ area: Area, overDays days: Double, at date: Date = Date()) -> Double? {
        let done = area.doneAt.filter { $0 <= date }.sorted()
        guard let first = done.first else { return nil }
        let start = max(first, date.addingTimeInterval(-days * 86_400))
        let span = date.timeIntervalSince(start)
        guard span > 0 else { return 10 }
        // Sampled every few hours: plenty for something measured in days.
        let steps = max(1, Int(span / (6 * 3_600)))
        var sum = 0.0
        var i = done.startIndex
        var last: Date?
        for k in 0...steps {
            let t = start.addingTimeInterval(span * Double(k) / Double(steps))
            while i < done.endIndex, done[i] <= t { last = done[i]; i += 1 }
            if let last { sum += value(area, last: last, at: t) }
        }
        return sum / Double(steps + 1)
    }

    /// How pressing it is to do again, 0 to 10, for the focus list: 0 just after doing it, rising
    /// slowly and then steeply to 10 when it is due (and 10 while overdue). Unlike `now`, which
    /// stays at 10 until it is due, this says it is coming up. Nil if never done.
    public static func urgency(_ area: Area, at date: Date = Date()) -> Double? {
        guard area.kind.isRepeating, area.everyDays > 0,
              let last = area.doneAt.filter({ $0 <= date }).max() else { return nil }
        let span = due(after: last, area).timeIntervalSince(last)
        guard span > 0 else { return 10 }
        let x = date.timeIntervalSince(last) / span
        if x >= 1 { return 10 }
        // Doubles each fifth of the way: about 1.5 halfway, 5 at 80%, 7 at 90%, 10 when due.
        let k = 5.0
        return 10 * (pow(2, k * max(0, x)) - 1) / (pow(2, k) - 1)
    }

    /// When it is next due (it starts to fade after this); nil if never done.
    public static func due(_ area: Area) -> Date? {
        area.doneAt.max().map { due(after: $0, area) }
    }
}

/// The stretch of time the wheel shows.
public enum TimeFrame: String, CaseIterable, Identifiable, Sendable {
    case now, month, year
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .now: "Right now"
        case .month: "Last month"
        case .year: "Last year"
        }
    }

    /// The length of the window in days; nil for right now.
    public var days: Int? {
        switch self {
        case .now: nil
        case .month: 30
        case .year: 365
        }
    }
}

public extension AreaTree {
    /// A check-in standing for `frame`, to draw and score like a saved one.
    ///
    /// Right now: the latest check-in. Last month / year: each rated area's average over the
    /// check-ins in that window (the latest check-in's when there are none in it). Either way a
    /// fading area that has been done uses its own value for the frame. Importance and notes come
    /// from the latest check-in. Nil when there is nothing to show.
    func framed(_ frame: TimeFrame, checkIns: [CheckIn], today: String, at date: Date = Date()) -> CheckIn? {
        let latest = checkIns.last
        let window: [CheckIn] = frame.days.map { n in
            checkIns.filter { c in (CalendarDate.daysBetween(c.date, today) ?? .max) < n }
        } ?? []
        var items = latest?.items ?? [:]
        var any = latest != nil
        for a in areas where !hasKids(a.id) {
            var value: Double?
            if a.kind == .practice {
                // Skill as rated (averaged over the window), keeping up from when it was practised.
                var item = items[a.id] ?? CheckInItem(score: nil, importance: ownImportance(latest, a))
                if !window.isEmpty {
                    let scores = window.compactMap { inherited($0, a) }
                    if !scores.isEmpty { item.score = scores.reduce(0, +) / Double(scores.count) }
                }
                item.keep = frame.days.map { Fading.average(a, overDays: Double($0), at: date) } ?? Fading.now(a, at: date)
                if item.score != nil || item.keep != nil { any = true; items[a.id] = item }
                continue
            }
            if a.kind == .fading {
                value = frame.days.map { Fading.average(a, overDays: Double($0), at: date) } ?? Fading.now(a, at: date)
            }
            if value == nil, !window.isEmpty {
                let scores = window.compactMap { score($0, a) }
                if !scores.isEmpty { value = scores.reduce(0, +) / Double(scores.count) }
            }
            guard let value else { continue }
            any = true
            items[a.id] = CheckInItem(score: value, importance: ownImportance(latest, a), note: nil)
        }
        guard any else { return nil }
        return CheckIn(id: "frame-" + frame.rawValue, date: today, createdAt: latest?.createdAt ?? "", items: items)
    }
}
