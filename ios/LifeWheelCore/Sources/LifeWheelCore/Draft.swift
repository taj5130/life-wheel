import Foundation

/// A check-in being written or edited (spec section 4, "Check-in").
public struct CheckInDraft: Hashable, Sendable {
    /// The check-in being edited, or nil for a new one.
    public var editingId: String?
    public var date: String
    public var reflection: String
    /// Scores of bottom-level areas, 0...10 in whole steps.
    public var scores: [String: Double]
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
    public static func new(tree: AreaTree, base: CheckIn?, date: String) -> CheckInDraft {
        var d = CheckInDraft(date: date)
        for a in tree.areas {
            d.importance[a.id] = tree.importance(base, a)
            if !tree.hasKids(a.id) {
                d.scores[a.id] = (tree.inherited(base, a)).map { min(10, max(0, $0.rounded())) } ?? 5
            }
        }
        return d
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

    /// The `p_items` of `save_check_in`: one item per active area, `score` only for bottom-level
    /// areas, `importance` for all, `note` only for top-level areas (spec section 2).
    public func saveItems(tree: AreaTree) -> [SaveItem] {
        tree.areas.map { a in
            let leaf = !tree.hasKids(a.id)
            let top = tree.parentOf(a) == nil
            let note = top ? notes[a.id]?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            return SaveItem(
                areaId: a.id,
                score: leaf ? Int(min(10, max(0, score(of: a).rounded()))) : nil,
                importance: max(0, min(5, importance(of: a))),
                note: (note?.isEmpty ?? true) ? nil : note
            )
        }
    }
}

public extension CheckIn {
    /// Items for re-saving a deleted check-in (undo), restricted to areas that still exist.
    func saveItems(knownAreaIds: Set<String>) -> [SaveItem] {
        items.compactMap { id, item in
            guard knownAreaIds.contains(id) else { return nil }
            return SaveItem(areaId: id, score: item.score.map { Int($0.rounded()) }, importance: item.importance, note: item.note)
        }
        .sorted { $0.areaId < $1.areaId }
    }
}
