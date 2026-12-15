import Foundation

/// A check-in being written or edited (spec section 4, "Check-in").
public struct CheckInDraft: Hashable, Sendable {
    /// The check-in being edited, or nil for a new one.
    public var editingId: String?
    public var date: String
    public var reflection: String
    /// Scores of bottom-level areas, 0...10 in whole steps.
    public var scores: [String: Double]
    /// Importance of bottom-level areas. A parent's is worked out from these (see `AreaTree.importance`).
    public var importance: [String: Int]
    /// Notes of top-level areas.
    public var notes: [String: String]

    public init(editingId: String? = nil, date: String, reflection: String = "", scores: [String: Double] = [:], importance: [String: Int] = [:], notes: [String: String] = [:]) {
        self.editingId = editingId
        self.date = date
        self.reflection = reflection
        self.scores = scores
        self.importance = importance
        self.notes = notes
    }

    /// A new draft starting from `base` (normally the latest check-in): its scores (inherited for
    /// bottom-level areas without their own) and importance, or 5 and the default importance.
    /// With `now`, an area that fades and has been done is set to where it stands (`followFading`).
    public static func new(tree: AreaTree, base: CheckIn?, date: String, now: Date? = nil) -> CheckInDraft {
        var d = CheckInDraft(date: date)
        for a in tree.areas where !tree.hasKids(a.id) {
            d.importance[a.id] = tree.ownImportance(base, a)
            d.scores[a.id] = (tree.inherited(base, a)).map { min(10, max(0, $0.rounded())) } ?? 5
        }
        if let now { d.followFading(tree: tree, now: now) }
        return d
    }

    /// The moment a new check-in records areas that fade at: `now`, or the end of its day when it
    /// is dated before today.
    public func fadingMoment(now: Date, calendar: Calendar = .current) -> Date {
        guard let noon = CalendarDate.date(from: date, calendar: calendar),
              let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: noon)) else { return now }
        return min(now, next.addingTimeInterval(-1))
    }

    /// Whether `a` is recorded as it stands and not rated: an area that fades and has been done,
    /// in a new check-in. (An edit of a saved check-in keeps what was saved that day, and one that
    /// has never been done has nothing to follow yet.)
    public func followsFading(_ a: Area, now: Date, calendar: Calendar = .current) -> Bool {
        editingId == nil && a.kind == .fading && Fading.now(a, at: fadingMoment(now: now, calendar: calendar)) != nil
    }

    /// Sets the score of every area that `followsFading` to where it stands, in whole numbers.
    public mutating func followFading(tree: AreaTree, now: Date, calendar: Calendar = .current) {
        guard editingId == nil else { return }
        let at = fadingMoment(now: now, calendar: calendar)
        for a in tree.areas where a.kind == .fading && !tree.hasKids(a.id) {
            if let v = Fading.now(a, at: at) { scores[a.id] = min(10, max(0, v.rounded())) }
        }
    }

    /// A draft editing `checkIn`.
    public static func editing(tree: AreaTree, checkIn: CheckIn) -> CheckInDraft {
        var d = new(tree: tree, base: checkIn, date: checkIn.date)
        d.editingId = checkIn.id
        d.reflection = checkIn.reflection
        for a in tree.tops {
            if let n = checkIn.items[a.id]?.note, !n.isEmpty { d.notes[a.id] = n }
        }
        return d
    }

    public func score(of a: Area) -> Double { scores[a.id] ?? 5 }
    public func importance(of a: Area) -> Int { importance[a.id] ?? a.defaultImportance }

    /// The draft as a check-in so it can be scored and drawn like a saved one.
    public func asCheckIn(tree: AreaTree) -> CheckIn {
        var items: [String: CheckInItem] = [:]
        for a in tree.areas {
            let leaf = !tree.hasKids(a.id)
            items[a.id] = CheckInItem(
                score: leaf ? score(of: a) : nil,
                importance: importance(of: a),
                note: tree.parentOf(a) == nil ? notes[a.id] : nil
            )
        }
        return CheckIn(id: editingId ?? "draft", date: date, createdAt: "9999-12-31T23:59:59Z", reflection: reflection, items: items)
    }

    /// The items of a saved check-in: one item per active area, `score` only for bottom-level
    /// areas, `importance` for all (for a parent, its worked-out value rounded, never read back),
    /// `note` only for top-level areas (spec section 2).
    public func saveItems(tree: AreaTree) -> [SaveItem] {
        let drawn = asCheckIn(tree: tree)
        return tree.areas.map { a in
            let leaf = !tree.hasKids(a.id)
            let top = tree.parentOf(a) == nil
            let note = top ? notes[a.id]?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            return SaveItem(
                areaId: a.id,
                score: leaf ? Int(min(10, max(0, score(of: a).rounded()))) : nil,
                importance: leaf ? max(0, min(5, importance(of: a))) : Int(Format.round1(tree.importance(drawn, a)).rounded()),
                note: (note?.isEmpty ?? true) ? nil : note
            )
        }
    }
}
