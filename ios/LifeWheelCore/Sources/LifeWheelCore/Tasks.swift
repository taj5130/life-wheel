import Foundation

/// A one-off thing to do under an area ("Book the dentist" under Health). Ticking it off removes
/// it. Repeating things are fading or practice areas, not tasks.
public struct AreaTask: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// "YYYY-MM-DD", or nil for no due date.
    public var due: String?

    public init(id: String, title: String, due: String? = nil) {
        self.id = id
        self.title = title
        self.due = due
    }
}

/// A task ranked in the focus list.
public struct TaskRow: Hashable, Sendable, Identifiable {
    public let task: AreaTask
    /// The area it is under.
    public let areaId: String
    /// The area at the scope's level that holds it (its wedge on the wheel).
    public let branchId: String
    /// The area's importance.
    public let importance: Double
    /// The area's gap below 10 (0 when it has no score).
    public let gap: Double
    /// How close the due date is, 0 to 10 (see `Tasks.urgency`); nil with no due date.
    public let urgency: Double?
    /// importance × max(gap, urgency): what the area's own row would be, pushed up as it comes due.
    public let priority: Double
    public var id: String { task.id }
}

public enum Tasks {
    /// How many days ahead a due date starts to count.
    public static let horizonDays: Double = 14

    /// How pressing a due date is, 0 to 10, on the same curve as `Fading.urgency`: 0 two weeks or
    /// more out, about 5 three days out, 10 on the day and while overdue. Nil without a due date.
    public static func urgency(due: String?, today: String) -> Double? {
        guard let due, let days = CalendarDate.daysBetween(today, due) else { return nil }
        let x = 1 - Double(days) / horizonDays
        if x >= 1 { return 10 }
        if x <= 0 { return 0 }
        let k = 5.0
        return 10 * (pow(2, k * x) - 1) / (pow(2, k) - 1)
    }
}

public extension AreaTree {
    /// Every task under the scope (the whole tree when nil), ranked like focus rows. Archived
    /// areas' tasks are left out.
    func taskRows(_ c: CheckIn?, scope scopeId: String? = nil, today: String) -> [TaskRow] {
        let inScope: [Area] = scopeId.map { s in (byId[s].map { [$0] } ?? []) + descendants(of: s) } ?? areas
        var seen: Set<String> = []
        var rows: [TaskRow] = []
        for a in inScope where !a.tasks.isEmpty && seen.insert(a.id).inserted {
            let path = path(to: a.id)
            let branch: String
            if let s = scopeId, let i = path.firstIndex(where: { $0.id == s }) {
                branch = i + 1 < path.count ? path[i + 1].id : a.id
            } else {
                branch = path.first?.id ?? a.id
            }
            let w = importance(c, a)
            let gap = score(c, a).map { max(0, 10 - $0) } ?? 0
            for t in a.tasks {
                let u = Tasks.urgency(due: t.due, today: today)
                rows.append(TaskRow(task: t, areaId: a.id, branchId: branch, importance: w, gap: gap,
                                    urgency: u, priority: w * max(gap, u ?? 0)))
            }
        }
        return rows.sorted { l, r in
            if l.priority != r.priority { return l.priority > r.priority }
            // Then soonest due, then undated.
            switch (l.task.due, r.task.due) {
            case let (a?, b?): return a < b
            case (.some, nil): return true
            default: return false
            }
        }
    }
}
