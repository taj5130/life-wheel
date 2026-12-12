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
    /// For a fading area: how many days doing it lasts.
    public var everyDays: Double
    /// For a fading area: when you did it.
    public var doneAt: [Date]
    /// One-off tasks under it (see `AreaTask`).
    public var tasks: [AreaTask]

    public init(id: String, parentId: String?, name: String, sortOrder: Int, defaultImportance: Int,
                archived: Bool = false, alsoUnder: [String] = [], kind: AreaKind = .score,
                everyDays: Double = Fading.defaultEvery, doneAt: [Date] = [], tasks: [AreaTask] = []) {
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
        self.tasks = tasks
    }

    private enum CodingKeys: String, CodingKey {
        case id, parentId, name, sortOrder, defaultImportance, archived, alsoUnder, kind, everyDays, doneAt, tasks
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
        tasks = (try? c.decodeIfPresent([AreaTask].self, forKey: .tasks)) ?? []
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
