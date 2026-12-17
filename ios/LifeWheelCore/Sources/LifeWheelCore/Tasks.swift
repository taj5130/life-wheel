import Foundation

/// How far off a one-off task is meant for.
public enum TaskTerm: String, CaseIterable, Sendable, Identifiable {
    /// To do now: ranked in the focus list.
    case short
    /// For later: it waits on its area's page until it is made short term or comes due.
    case medium
    /// For some day: as `medium`, listed after it.
    case long

    public var id: String { rawValue }

    /// Short first.
    public var order: Int {
        switch self {
        case .short: 0
        case .medium: 1
        case .long: 2
        }
    }

    public var title: String {
        switch self {
        case .short: "Short term"
        case .medium: "Medium term"
        case .long: "Long term"
        }
    }

    /// For where there is little room: "Short".
    public var shortTitle: String {
        switch self {
        case .short: "Short"
        case .medium: "Medium"
        case .long: "Long"
        }
    }
}

/// One of the smaller steps a task has been broken down into (which makes the task a project).
/// Unlike a task, a step that is ticked stays, so the task shows how far along it is.
public struct TaskStep: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// When it was ticked, as a timestamp (see `ExportCodec.timestamp`); nil while it is to do.
    public var doneAt: String?

    public var done: Bool { doneAt != nil }

    public init(id: String, title: String, doneAt: String? = nil) {
        self.id = id
        self.title = title
        self.doneAt = doneAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, doneAt
    }

    /// A `doneAt` that is not a timestamp is ignored: the step is to do.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        doneAt = ((try? c.decodeIfPresent(String.self, forKey: .doneAt)) ?? nil)
            .flatMap { ExportCodec.date(fromTimestamp: $0) == nil ? nil : $0 }
    }

    /// `doneAt` is written only when the step is done.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(doneAt, forKey: .doneAt)
    }
}

/// A one-off thing to do under an area ("Book the dentist" under Health). Ticking it off moves
/// it to the area's done list. Repeating things are fading or practice areas, not tasks.
public struct AreaTask: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// "YYYY-MM-DD", or nil for no due date.
    public var due: String?
    /// Short-term tasks are ranked in the focus list; medium- and long-term ones wait on the area's
    /// page until their due date is near (see `ranks`).
    public var term: TaskTerm
    /// Its own importance, 0 to 5, set when it is added or later; nil follows its area's importance.
    /// It stands in for the area's importance when the task is ranked.
    public var importance: Int?
    /// The steps of a task that has been split into several, in the order to do them; empty for a
    /// plain task. The focus list shows such a task as its next step.
    public var steps: [TaskStep]
    /// When it was ticked off, as a timestamp (see `ExportCodec.timestamp`); nil while it is to do.
    public var doneAt: String?

    public var done: Bool { doneAt != nil }

    public init(id: String, title: String, due: String? = nil, term: TaskTerm = .short, importance: Int? = nil,
                steps: [TaskStep] = [], doneAt: String? = nil) {
        self.id = id
        self.title = title
        self.due = due
        self.term = term
        self.importance = importance.map { min(5, max(0, $0)) }
        self.steps = steps
        self.doneAt = doneAt
    }

    /// The first step not done yet; nil for a plain task, and when every step is done.
    public var nextStep: TaskStep? { steps.first { !$0.done } }

    /// What there is to do for it now: its next step, or the task itself (a plain task, and one
    /// whose steps are all done and that is left to tick off).
    public var nextTitle: String { nextStep?.title ?? title }

    /// How many of its steps are done.
    public var stepsDone: Int { steps.filter(\.done).count }

    /// "1 of 3"; nil for a plain task.
    public var progress: String? { steps.isEmpty ? nil : "\(stepsDone) of \(steps.count)" }

    /// "Step 2 of 3": where its next step comes among them. Nil for a plain task, and when every
    /// step is done.
    public var nextStepPlace: String? {
        guard let next = nextStep, let i = steps.firstIndex(where: { $0.id == next.id }) else { return nil }
        return "Step \(i + 1) of \(steps.count)"
    }

    /// "All 3 steps done" once they are; nil before, and for a plain task.
    public var allStepsDone: String? {
        guard !steps.isEmpty, nextStep == nil else { return nil }
        return steps.count == 1 ? "Its one step is done" : "All \(steps.count) steps done"
    }

    /// Ticks a step (`at` is when, as a timestamp) or, with nil, unticks it. A step already
    /// ticked keeps the time it was first ticked.
    public mutating func setStep(_ stepId: String, doneAt at: String?) {
        guard let i = steps.firstIndex(where: { $0.id == stepId }) else { return }
        if at != nil, steps[i].done { return }
        steps[i].doneAt = at
    }

    /// Moves a step one place up (`by: -1`) or down (`by: 1`); nothing at either end.
    public mutating func moveStep(_ stepId: String, by offset: Int) {
        guard let i = steps.firstIndex(where: { $0.id == stepId }) else { return }
        let j = i + offset
        guard steps.indices.contains(j), j != i else { return }
        steps.swapAt(i, j)
    }

    /// Whether it is ranked in the focus list today: a short-term task always, a medium- or
    /// long-term one once its due date is within `Tasks.horizonDays`, or past.
    public func ranks(today: String) -> Bool {
        term == .short || (Tasks.urgency(due: due, today: today) ?? 0) > 0
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, due, term, importance, steps, doneAt
    }

    /// A step that cannot be read is left out without losing the others.
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    /// A task stored before there were terms has none and is short term, as is one whose term this
    /// version of the app does not know. One stored before there were steps has none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        due = try c.decodeIfPresent(String.self, forKey: .due)
        term = ((try? c.decodeIfPresent(String.self, forKey: .term)) ?? nil).flatMap(TaskTerm.init(rawValue:)) ?? .short
        // One stored before tasks had their own follows its area, as does one out of range.
        importance = ((try? c.decodeIfPresent(Int.self, forKey: .importance)) ?? nil).flatMap { (0...5).contains($0) ? $0 : nil }
        steps = ((try? c.decodeIfPresent([Lenient<TaskStep>].self, forKey: .steps)) ?? nil)?.compactMap(\.value) ?? []
        // A done time that is not a timestamp is ignored: the task is to do.
        doneAt = ((try? c.decodeIfPresent(String.self, forKey: .doneAt)) ?? nil)
            .flatMap { ExportCodec.date(fromTimestamp: $0) == nil ? nil : $0 }
    }

    /// The term is written only when it is not short, the steps only when there are any and
    /// `doneAt` only when it is done, so a plain short-term task to do is stored as before.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(due, forKey: .due)
        if term != .short { try c.encode(term.rawValue, forKey: .term) }
        try c.encodeIfPresent(importance, forKey: .importance)
        if !steps.isEmpty { try c.encode(steps, forKey: .steps) }
        try c.encodeIfPresent(doneAt, forKey: .doneAt)
    }
}

/// Something ticked off: a task, or one of the smaller steps of a task.
public struct DoneItem: Hashable, Sendable, Identifiable {
    /// The task's id; for a step, the task's and the step's.
    public let id: String
    public let title: String
    /// The area the task is under.
    public let areaId: String
    /// For a step, the task it is part of.
    public let taskTitle: String?
    public let doneAt: Date
}

/// A task ranked in the focus list.
public struct TaskRow: Hashable, Sendable, Identifiable {
    public let task: AreaTask
    /// The area it is under.
    public let areaId: String
    /// The area at the scope's level that holds it (its wedge on the wheel).
    public let branchId: String
    /// The importance it is ranked with: its own (`AreaTask.importance`), else its area's.
    public let importance: Double
    /// The area's gap below 10 (0 when it has no score).
    public let gap: Double
    /// How close the due date is, 0 to 10 (see `Tasks.urgency`); nil with no due date.
    public let urgency: Double?
    /// For a short-term task, importance × max(gap, urgency): what the area's own row would be,
    /// pushed up as it comes due. For a medium- or long-term one, importance × urgency: nothing
    /// until its due date is near, then climbing with it.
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

    /// Order by due date: the soonest first, then the ones without one.
    public static func sooner(_ l: String?, _ r: String?) -> Bool {
        switch (l, r) {
        case let (a?, b?): return a < b
        case (.some, nil): return true
        default: return false
        }
    }
}

public extension AreaTree {
    /// The tasks under the scope (the whole tree when nil) that rank today (`AreaTask.ranks`),
    /// ranked like focus rows. Archived areas' tasks are left out.
    func taskRows(_ c: CheckIn?, scope scopeId: String? = nil, today: String) -> [TaskRow] {
        allTaskRows(c, scope: scopeId, today: today)
            .filter { $0.task.ranks(today: today) }
            .sorted { l, r in
                if l.priority != r.priority { return l.priority > r.priority }
                return Tasks.sooner(l.task.due, r.task.due)
            }
    }

    /// The tasks under the scope that do not rank today: the medium-term ones, then the long-term
    /// ones, each with the ones under the areas that most need work first.
    func waitingTaskRows(_ c: CheckIn?, scope scopeId: String? = nil, today: String) -> [TaskRow] {
        allTaskRows(c, scope: scopeId, today: today)
            .filter { !$0.task.ranks(today: today) }
            .enumerated()
            .sorted { l, r in
                let (a, b) = (l.element, r.element)
                if a.task.term != b.task.term { return a.task.term.order < b.task.term.order }
                let (pa, pb) = (a.importance * a.gap, b.importance * b.gap)
                if pa != pb { return pa > pb }
                if a.task.due != b.task.due { return Tasks.sooner(a.task.due, b.task.due) }
                return l.offset < r.offset
            }
            .map(\.element)
    }

    /// What was ticked off after `after` and up to `until` (nil: no limit on that side), the latest
    /// first: tasks, and the smaller steps of tasks that were not themselves ticked off in that
    /// time (a finished task stands for its steps).
    func done(after: Date?, until: Date?) -> [DoneItem] {
        func within(_ at: String?) -> Date? {
            guard let at, let d = ExportCodec.date(fromTimestamp: at) else { return nil }
            if let after, d <= after { return nil }
            if let until, d > until { return nil }
            return d
        }
        var out: [DoneItem] = []
        for a in areas {
            for t in a.allTasks {
                if let d = within(t.doneAt) {
                    out.append(DoneItem(id: t.id, title: t.title, areaId: a.id, taskTitle: nil, doneAt: d))
                    continue
                }
                for s in t.steps {
                    if let d = within(s.doneAt) {
                        out.append(DoneItem(id: t.id + "/" + s.id, title: s.title, areaId: a.id, taskTitle: t.title, doneAt: d))
                    }
                }
            }
        }
        return out.enumerated()
            .sorted { l, r in l.element.doneAt != r.element.doneAt ? l.element.doneAt > r.element.doneAt : l.offset < r.offset }
            .map(\.element)
    }

    /// Every task still to do under the scope, in the areas' order.
    private func allTaskRows(_ c: CheckIn?, scope scopeId: String?, today: String) -> [TaskRow] {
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
            let areaImportance = importance(c, a)
            let gap = score(c, a).map { max(0, 10 - $0) } ?? 0
            for t in a.tasks {
                let w = t.importance.map(Double.init) ?? areaImportance
                let u = Tasks.urgency(due: t.due, today: today)
                rows.append(TaskRow(task: t, areaId: a.id, branchId: branch, importance: w, gap: gap,
                                    urgency: u, priority: w * (t.term == .short ? max(gap, u ?? 0) : u ?? 0)))
            }
        }
        return rows
    }
}
