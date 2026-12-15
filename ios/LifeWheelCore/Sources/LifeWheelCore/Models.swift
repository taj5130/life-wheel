import Foundation

/// A life area. Areas form a tree: `parentId == nil` is a top-level area.
/// Mirrors the shared `Area` shape in spec/SPEC.md section 2.
public struct Area: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var parentId: String?
    public var name: String
    public var sortOrder: Int
    public var defaultImportance: Int
    public var archived: Bool
    /// Other areas it also shows under, besides its own parent: one sub-area can count toward
    /// several areas ("Software engineering books" under Reading and under Software engineering).
    /// It is rated once and its score feeds every parent it is under.
    public var alsoUnder: [String]
    /// Rated in check-ins, or something that fades after you do it (see `Fading`).
    public var kind: AreaKind
    /// For a fading area: how many days doing it lasts. It is due that many days after the day
    /// you did it.
    public var everyDays: Double
    /// For a fading area: when you did it.
    public var doneAt: [Date]
    /// For a fading area: the time of day it is due by, in minutes after midnight (21 * 60 for
    /// "by 9 pm"). Nil: due by the end of the day (see `Fading.due(after:_:calendar:)`).
    public var dueMinute: Int?
    /// For a fading area: how many days after it is due it takes to reach 0. Nil: `everyDays`.
    public var fadeDays: Double?
    /// The one-off tasks under it (see `AreaTask`), the ones ticked off included: `tasks` are the
    /// ones still to do, `doneTasks` the others.
    public var allTasks: [AreaTask]
    /// For a fading or practice area: which notifications to send around its due date.
    public var reminders: AreaReminders
    /// What a 10 looks like for this area, in the person's own words; "" until they say.
    public var ten: String

    public init(id: String, parentId: String?, name: String, sortOrder: Int, defaultImportance: Int,
                archived: Bool = false, alsoUnder: [String] = [], kind: AreaKind = .score,
                everyDays: Double = Fading.defaultEvery, doneAt: [Date] = [], dueMinute: Int? = nil,
                fadeDays: Double? = nil, tasks: [AreaTask] = [], reminders: AreaReminders = .none,
                ten: String = "") {
        self.id = id
        self.parentId = parentId
        self.name = name
        self.sortOrder = sortOrder
        self.defaultImportance = defaultImportance
        self.archived = archived
        self.alsoUnder = alsoUnder
        self.kind = kind
        self.everyDays = everyDays
        self.doneAt = doneAt
        self.dueMinute = dueMinute
        self.fadeDays = fadeDays
        self.allTasks = tasks
        self.reminders = reminders
        self.ten = ten
    }

    private enum CodingKeys: String, CodingKey {
        case id, parentId, name, sortOrder, defaultImportance, archived, alsoUnder, kind, everyDays, doneAt, dueMinute, fadeDays, reminders, ten
        case allTasks = "tasks"
    }

    /// Lenient about `alsoUnder`, which older snapshots (the widget's) do not have.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        parentId = try c.decodeIfPresent(String.self, forKey: .parentId)
        name = try c.decode(String.self, forKey: .name)
        sortOrder = try c.decode(Int.self, forKey: .sortOrder)
        defaultImportance = try c.decode(Int.self, forKey: .defaultImportance)
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        alsoUnder = try c.decodeIfPresent([String].self, forKey: .alsoUnder) ?? []
        kind = (try? c.decodeIfPresent(AreaKind.self, forKey: .kind)) ?? .score
        everyDays = try c.decodeIfPresent(Double.self, forKey: .everyDays) ?? Fading.defaultEvery
        doneAt = try c.decodeIfPresent([Date].self, forKey: .doneAt) ?? []
        dueMinute = try? c.decodeIfPresent(Int.self, forKey: .dueMinute)
        fadeDays = try? c.decodeIfPresent(Double.self, forKey: .fadeDays)
        allTasks = (try? c.decodeIfPresent([AreaTask].self, forKey: .allTasks)) ?? []
        reminders = (try? c.decodeIfPresent(AreaReminders.self, forKey: .reminders)) ?? .none
        ten = (try? c.decodeIfPresent(String.self, forKey: .ten)) ?? ""
    }
}

public extension Area {
    /// The tasks still to do, in their order.
    var tasks: [AreaTask] { allTasks.filter { !$0.done } }

    /// The tasks ticked off, the latest first.
    var doneTasks: [AreaTask] {
        allTasks.filter(\.done)
            .map { (task: $0, at: $0.doneAt.flatMap(ExportCodec.date(fromTimestamp:)) ?? .distantPast) }
            .enumerated()
            .sorted { l, r in l.element.at != r.element.at ? l.element.at > r.element.at : l.offset < r.offset }
            .map(\.element.task)
    }

    /// The longest "what a 10 looks like" kept.
    static let tenLimit = 1000

    /// `text` as it is stored: trimmed, and cut to `tenLimit`.
    static func cleanTen(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(tenLimit))
    }

    /// `ten` as one paragraph, for a place that shows only a line or two: its lines joined with
    /// " · " (a space after a line that already ends in punctuation), list marks dropped.
    var tenOneLine: String {
        var out = ""
        for raw in ten.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            for mark in ["- ", "• ", "* ", "– "] where line.hasPrefix(mark) {
                line = String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            if line.isEmpty { continue }
            if out.isEmpty {
                out = line
            } else if let last = out.last, ".!?,;:".contains(last) {
                out += " " + line
            } else {
                out += " · " + line
            }
        }
        return out
    }
}

/// One area's values inside a check-in.
public struct CheckInItem: Hashable, Codable, Sendable {
    /// 0 to 10, only for bottom-level areas; nil for parents.
    public var score: Double?
    /// 0 to 5. 0 drops the area (and its branch) out of every average.
    public var importance: Int
    /// Only for top-level areas.
    public var note: String?
    /// For a practice area shown on the wheel: how well it is being kept up (0 to 10), worked out
    /// from when it was practised. Never saved; `score` stays the skill you rated.
    public var keep: Double?

    public init(score: Double?, importance: Int, note: String? = nil, keep: Double? = nil) {
        self.score = score
        self.importance = importance
        self.note = note
        self.keep = keep
    }
}

/// A check-in. `date` is a calendar date "YYYY-MM-DD" (never converted through UTC);
/// `createdAt` is an ISO timestamp string used only to order check-ins on the same date.
public struct CheckIn: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var date: String
    public var createdAt: String
    public var reflection: String
    public var items: [String: CheckInItem]

    public init(id: String, date: String, createdAt: String, reflection: String = "", items: [String: CheckInItem]) {
        self.id = id
        self.date = date
        self.createdAt = createdAt
        self.reflection = reflection
        self.items = items
    }
}

/// One item of a check-in being saved (spec section 2, "Save check-in").
public struct SaveItem: Hashable, Sendable {
    public var areaId: String
    public var score: Int?
    public var importance: Int
    public var note: String?

    public init(areaId: String, score: Int?, importance: Int, note: String?) {
        self.areaId = areaId
        self.score = score
        self.importance = importance
        self.note = note
    }
}

/// Check-in ordering (spec section 3, rule 2): by date, then createdAt.
public enum CheckInOrder {
    /// Stable, like the reference's Array.prototype.sort: exact ties keep their input order.
    public static func sorted(_ list: [CheckIn]) -> [CheckIn] {
        list.enumerated()
            .sorted { x, y in
                let a = x.element, b = y.element
                if a.date != b.date { return a.date < b.date }
                if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                return x.offset < y.offset
            }
            .map(\.element)
    }

    /// The check-in immediately before `id` in `sorted`, or nil.
    public static func previous(of id: String, in sorted: [CheckIn]) -> CheckIn? {
        guard let i = sorted.firstIndex(where: { $0.id == id }), i > 0 else { return nil }
        return sorted[i - 1]
    }
}

/// The suggested starter areas (spec section 4, "Starter areas").
public enum StarterAreas {
    public struct Node: Sendable {
        public let name: String
        public let importance: Int
        public let children: [Node]
        public init(_ name: String, _ importance: Int, _ children: [Node] = []) {
            self.name = name
            self.importance = importance
            self.children = children
        }
    }

    public static let tree: [Node] = [
        Node("Health & body", 5, [Node("Sleep", 5), Node("Movement", 4), Node("Food", 3)]),
        Node("Work & career", 4),
        Node("Money", 3),
        Node("Partner & love", 4),
        Node("Family & friends", 4),
        Node("Fun & play", 2),
        Node("Growth & learning", 3),
        Node("Home & surroundings", 2),
    ]
}

/// The notifications for one fading or practice area: a while before it is due, when it is due,
/// and a while after. Each is on or off by itself and keeps its length while off.
///
/// An area due by a time of day is reminded around that time, to the minute. One due by the end of
/// a day (`Area.dueByEndOfDay`) is reminded at a time of day (`minute`): whole days before, on the
/// day, and whole days after.
public struct AreaReminders: Hashable, Codable, Sendable {
    public var before: Bool
    /// How long before it is due, in minutes.
    public var beforeMinutes: Int
    public var atDue: Bool
    public var after: Bool
    /// How long after it is due, in minutes.
    public var afterMinutes: Int
    /// For an area due by the end of a day: the time of day its reminders come at, in minutes
    /// after midnight.
    public var minute: Int

    /// 9 in the morning.
    public static let defaultMinute = 9 * 60
    /// The lengths offered for an area due by the end of a day, in days.
    public static let dayChoices = [1, 2, 3, 7]

    public init(before: Bool = false, beforeMinutes: Int = 1440, atDue: Bool = false,
                after: Bool = false, afterMinutes: Int = 1440, minute: Int = AreaReminders.defaultMinute) {
        self.before = before
        self.beforeMinutes = max(1, beforeMinutes)
        self.atDue = atDue
        self.after = after
        self.afterMinutes = max(1, afterMinutes)
        self.minute = (0..<1440).contains(minute) ? minute : AreaReminders.defaultMinute
    }

    /// Lenient: a key that is missing or not what it should be leaves that part as it starts.
    /// (What was saved before `minute` existed has no such key.)
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(before: (try? c.decodeIfPresent(Bool.self, forKey: .before)) ?? false,
                  beforeMinutes: (try? c.decodeIfPresent(Int.self, forKey: .beforeMinutes)) ?? 1440,
                  atDue: (try? c.decodeIfPresent(Bool.self, forKey: .atDue)) ?? false,
                  after: (try? c.decodeIfPresent(Bool.self, forKey: .after)) ?? false,
                  afterMinutes: (try? c.decodeIfPresent(Int.self, forKey: .afterMinutes)) ?? 1440,
                  minute: (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? AreaReminders.defaultMinute)
    }

    public static let none = AreaReminders()

    public var isOn: Bool { before || atDue || after }

    public enum Moment: String, Sendable { case before, due, after }

    /// A length in minutes as whole days, for an area due by the end of a day: the nearest of
    /// `dayChoices` (anything up to a day and a half is a day).
    public static func days(_ minutes: Int) -> Int {
        let d = Double(minutes) / 1440
        return dayChoices.min { abs(Double($0) - d) < abs(Double($1) - d) } ?? 1
    }

    /// When to notify for something due at `due`, earliest first.
    ///
    /// `byEndOfDay` is for an area due by the end of a day, when `due` is the midnight that ends
    /// it: its reminders come at `minute` on a day, so many days before the day it is due, on that
    /// day, and so many days after. Otherwise they are that long before `due`, at it and after it.
    public func moments(due: Date, byEndOfDay: Bool, calendar: Calendar = .current) -> [(moment: Moment, date: Date)] {
        var out: [(Moment, Date)] = []
        guard byEndOfDay else {
            if before { out.append((.before, due.addingTimeInterval(-Double(beforeMinutes) * 60))) }
            if atDue { out.append((.due, due)) }
            if after { out.append((.after, due.addingTimeInterval(Double(afterMinutes) * 60))) }
            return out
        }
        let day = Fading.dueDay(due, byEndOfDay: true, calendar: calendar)
        func at(_ offset: Int) -> Date? {
            calendar.date(byAdding: .day, value: offset, to: day).flatMap {
                calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: $0)
            }
        }
        if before, let d = at(-Self.days(beforeMinutes)) { out.append((.before, d)) }
        if atDue, let d = at(0) { out.append((.due, d)) }
        if after, let d = at(Self.days(afterMinutes)) { out.append((.after, d)) }
        return out
    }
}
