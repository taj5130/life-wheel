import Foundation

// Port of spec/reference/scoring.mjs. Keep the two in step: the tests in
// Tests/LifeWheelCoreTests check this file against spec/scoring-cases.json.

let maxDepth = 40

/// The active area tree (spec section 3, rule 1).
public struct AreaTree: Sendable {
    /// Non-archived areas sorted by sortOrder, then name, then id.
    public let areas: [Area]
    public let byId: [String: Area]
    /// Top-level areas, including areas whose parent is missing or archived.
    public let tops: [Area]
    private let kids: [String: [Area]]

    /// For each area shown somewhere besides its own parent, the other parents it is under.
    private let linkParents: [String: [String]]

    public init(_ all: [Area]) {
        let active = all.filter { !$0.archived }.sorted(by: AreaTree.treeOrder)
        var byId: [String: Area] = [:]
        for a in active { byId[a.id] = a }
        var kids: [String: [Area]] = [:]
        var tops: [Area] = []
        for a in active {
            if let p = a.parentId, byId[p] != nil {
                kids[p, default: []].append(a)
            } else {
                tops.append(a)
            }
        }
        // Links come after an area's own sub-areas. One that would put an area inside itself, or
        // under its own parent a second time, is ignored.
        func reaches(_ from: String, _ to: String) -> Bool {
            var stack = [from], seen: Set<String> = []
            while let id = stack.popLast() {
                if id == to { return true }
                guard seen.insert(id).inserted else { continue }
                stack += (kids[id] ?? []).map(\.id)
            }
            return false
        }
        var linkParents: [String: [String]] = [:]
        for a in active {
            for p in a.alsoUnder where byId[p] != nil && p != a.parentId && !(kids[p] ?? []).contains(where: { $0.id == a.id }) {
                guard !reaches(a.id, p) else { continue }
                kids[p, default: []].append(a)
                linkParents[a.id, default: []].append(p)
            }
        }
        self.areas = active
        self.byId = byId
        self.tops = tops
        self.kids = kids
        self.linkParents = linkParents
    }

    /// The other areas `id` is linked under (only the links that hold).
    public func linkedParents(of id: String) -> [Area] {
        (linkParents[id] ?? []).compactMap { byId[$0] }
    }

    /// Whether `id` shows under `parentId` as a link rather than as one of its own sub-areas.
    public func isLink(_ id: String, under parentId: String?) -> Bool {
        guard let parentId else { return false }
        return linkParents[id]?.contains(parentId) ?? false
    }

    static func treeOrder(_ a: Area, _ b: Area) -> Bool {
        if a.sortOrder != b.sortOrder { return a.sortOrder < b.sortOrder }
        switch a.name.localizedCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id < b.id
        }
    }

    public func kidsOf(_ id: String) -> [Area] { kids[id] ?? [] }

    public func hasKids(_ id: String) -> Bool { !(kids[id]?.isEmpty ?? true) }

    /// Children of `scopeId`, or the top level when nil.
    public func level(_ scopeId: String?) -> [Area] {
        guard let scopeId else { return tops }
        return kidsOf(scopeId)
    }

    public func parentOf(_ a: Area) -> Area? {
        guard let p = a.parentId else { return nil }
        return byId[p]
    }

    /// Ancestors of `id` from the top level down to and including the area itself.
    public func path(to id: String) -> [Area] {
        var out: [Area] = []
        var node = byId[id]
        var i = 0
        while let n = node, i < maxDepth {
            out.insert(n, at: 0)
            node = parentOf(n)
            i += 1
        }
        return out
    }

    /// Names from below `ancestor` down to `node` (exclusive of the ancestor), through links too.
    public func pathNames(from ancestorId: String, to nodeId: String) -> [String] {
        if let route = route(from: ancestorId, to: nodeId) { return route.map(\.name) }
        var out: [String] = []
        var node = byId[nodeId]
        var i = 0
        while let n = node, n.id != ancestorId, i < maxDepth {
            out.insert(n.name, at: 0)
            node = parentOf(n)
            i += 1
        }
        return out
    }

    /// The areas from below `ancestor` down to `node`, preferring own parents over links.
    func route(from ancestorId: String, to nodeId: String) -> [Area]? {
        // Own parents first: the usual case, and the shortest answer when both exist.
        var own: [Area] = []
        var node = byId[nodeId]
        var i = 0
        while let n = node, i < maxDepth {
            if n.id == ancestorId { return own }
            own.insert(n, at: 0)
            node = parentOf(n)
            i += 1
        }
        func walk(_ id: String, _ depth: Int) -> [Area]? {
            guard depth < maxDepth else { return nil }
            for k in kidsOf(id) {
                if k.id == nodeId { return [k] }
                if let rest = walk(k.id, depth + 1) { return [k] + rest }
            }
            return nil
        }
        return walk(ancestorId, 0)
    }

    /// All descendants of `id`, depth first.
    public func descendants(of id: String) -> [Area] {
        var out: [Area] = []
        var seen: Set<String> = []
        func walk(_ pid: String, _ depth: Int) {
            guard depth < maxDepth else { return }
            for k in kidsOf(pid) where seen.insert(k.id).inserted {
                out.append(k)
                walk(k.id, depth + 1)
            }
        }
        walk(id, 0)
        return out
    }

    /// Tree order, depth first, with each area's depth (0 = top level).
    /// `under` limits it to the descendants of one area (depth then counts from 1 below it).
    public func flattened(under rootId: String? = nil) -> [TreeRow] {
        var out: [TreeRow] = []
        func walk(_ list: [Area], _ parent: String?, _ path: String, _ depth: Int) {
            guard depth < maxDepth else { return }
            for a in list {
                let p = path + "/" + a.id
                out.append(TreeRow(area: a, depth: depth, parentId: parent, isLink: isLink(a.id, under: parent), path: p))
                walk(kidsOf(a.id), a.id, p, depth + 1)
            }
        }
        if let rootId { walk(kidsOf(rootId), rootId, rootId, 1) } else { walk(tops, nil, "", 0) }
        return out
    }
}

/// One row of a flattened tree. A linked area appears once under each area it is in, so a row
/// is told apart by where it sits, not by its area alone.
public struct TreeRow: Identifiable, Hashable, Sendable {
    public let area: Area
    public let depth: Int
    /// The area it is shown under here (nil at the top level).
    public var parentId: String? = nil
    /// Shown here as a link: its own parent is elsewhere.
    public var isLink: Bool = false
    /// The ids from the top down to this row, which is what makes it unique.
    public var path: String = ""
    public var id: String { path.isEmpty ? area.id : path }
}

// MARK: - Rules 3 to 8

public extension AreaTree {
    /// The importance rated for an area: stored in the check-in (clamped), or the area's default.
    /// Only bottom-level areas are rated; for a parent this is kept in the file but never used.
    func ownImportance(_ c: CheckIn?, _ a: Area) -> Int {
        guard let v = c?.items[a.id]?.importance else { return a.defaultImportance }
        return max(0, min(5, v))
    }

    /// Rule 3: a bottom-level area's rated importance; a parent's is the mean importance of its
    /// sub-areas above 0, or 0 when there are none.
    func importance(_ c: CheckIn?, _ a: Area) -> Double {
        importance(c, a, depth: 0)
    }

    private func importance(_ c: CheckIn?, _ a: Area, depth: Int) -> Double {
        let kids = depth < maxDepth ? kidsOf(a.id) : []
        if kids.isEmpty { return Double(ownImportance(c, a)) }
        var n = 0.0, s = 0.0
        for k in kids {
            let q = importance(c, k, depth: depth + 1)
            if q > 0 { n += 1; s += q }
        }
        return n != 0 ? s / n : 0
    }

    private func raw(_ c: CheckIn?, _ a: Area) -> Double? {
        c?.items[a.id]?.score
    }

    /// Rule 4: the first stored score walking from `a` up through its ancestors.
    func inherited(_ c: CheckIn?, _ a: Area) -> Double? {
        var node: Area? = a
        var i = 0
        while let n = node, i < maxDepth {
            i += 1
            if let v = raw(c, n) { return v }
            node = parentOf(n)
        }
        return nil
    }

    /// Rule 5: children with importance > 0.
    func liveKids(_ c: CheckIn?, _ a: Area) -> [Area] {
        kidsOf(a.id).filter { importance(c, $0) > 0 }
    }

    /// Rule 6.
    func score(_ c: CheckIn?, _ a: Area) -> Double? {
        score(c, a, depth: 0)
    }

    private func score(_ c: CheckIn?, _ a: Area, depth: Int) -> Double? {
        guard let c, depth <= maxDepth else { return nil }
        // A practice area's score is the skill you rated; keeping up only affects its priority.
        if kidsOf(a.id).isEmpty { return inherited(c, a) }
        var w = 0.0, s = 0.0
        for k in liveKids(c, a) {
            if let v = score(c, k, depth: depth + 1) {
                let q = importance(c, k)
                w += q
                s += q * v
            }
        }
        return w != 0 ? s / w : raw(c, a)
    }

    /// How well a practice area is kept up, when `c` says (only on the wheel, not in saved check-ins).
    func keepingUp(_ c: CheckIn?, _ a: Area) -> Double? {
        guard a.kind == .practice else { return nil }
        return c?.items[a.id]?.keep
    }

    /// Rule 7: importance-weighted mean of the top-level scores.
    func overall(_ c: CheckIn?) -> Double? {
        guard let c else { return nil }
        var w = 0.0, s = 0.0
        for a in tops {
            let q = importance(c, a)
            if let v = score(c, a), q > 0 {
                w += q
                s += q * v
            }
        }
        return w != 0 ? s / w : nil
    }

    /// The score of a scope: the area's score, or `overall` for the top level.
    func scopeScore(_ c: CheckIn?, _ scopeId: String?) -> Double? {
        guard let scopeId else { return overall(c) }
        guard let a = byId[scopeId] else { return nil }
        return score(c, a)
    }

    /// Rule 8: bottom-level areas under `a` with their share of a's wedge (shares sum to 1).
    func leaves(_ c: CheckIn?, _ a: Area) -> [Leaf] {
        leaves(c, a, share: 1, depth: 0)
    }

    private func leaves(_ c: CheckIn?, _ a: Area, share: Double, depth: Int) -> [Leaf] {
        let live = depth < maxDepth ? liveKids(c, a) : []
        if live.isEmpty { return [Leaf(area: a, share: share)] }
        let total = live.reduce(0.0) { $0 + importance(c, $1) }
        return live.flatMap { k in
            leaves(c, k, share: share * importance(c, k) / total, depth: depth + 1)
        }
    }
}

public struct Leaf: Hashable, Sendable {
    public let area: Area
    public let share: Double
}

// MARK: - Rule 9: focus

public struct FocusRow: Hashable, Sendable, Identifiable {
    /// A bottom-level area.
    public let areaId: String
    /// The area at the scope's level that holds it: its wedge on the wheel (itself when it has no parent there).
    public let branchId: String
    public let score: Double?
    public let importance: Double
    public let priority: Double
    public let scoreChange: Double?
    public let importanceChange: Double
    public var hot: Bool
    /// Next in line after the hot rows: worth working on too (soft coral).
    public var warm: Bool = false
    /// For an area with a due date: how close it is (0 to 10, see `Fading.urgency`). The
    /// priority uses this instead of the gap below 10 when it is larger.
    public var urgency: Double? = nil
    public var id: String { areaId }
}

public extension AreaTree {
    /// The areas above a focus row's area, from its wedge down to its parent ("Health & body", "Sleep");
    /// empty for an area that is its own wedge.
    func pathAbove(_ row: FocusRow) -> [String] {
        guard row.branchId != row.areaId, let branch = byId[row.branchId] else { return [] }
        return [branch.name] + pathNames(from: row.branchId, to: row.areaId).dropLast()
    }
}

public extension AreaTree {
    /// Where to focus: the bottom-level areas under the scope (the whole tree when nil), each ranked
    /// by its own importance × distance from 10, wherever it sits.
    ///
    /// Hot/warm are ratio-based: when priorities cluster (scores are close together), more items light up.
    func focus(_ c: CheckIn?, _ prev: CheckIn?, scope scopeId: String? = nil, at now: Date = Date()) -> [FocusRow] {
        var bottom: [(area: Area, branchId: String)] = []
        func walk(_ list: [Area], _ branchId: String?, _ depth: Int) {
            for a in list {
                let kids = depth < maxDepth ? kidsOf(a.id) : []
                if kids.isEmpty { bottom.append((a, branchId ?? a.id)) } else { walk(kids, branchId ?? a.id, depth + 1) }
            }
        }
        walk(level(scopeId), nil, 0)
        // A linked area is reached once per parent; it is listed once, in its own branch when that is here.
        var firstAt: [String: Int] = [:]
        var unique: [(area: Area, branchId: String)] = []
        for b in bottom {
            if let i = firstAt[b.area.id] {
                if path(to: b.area.id).contains(where: { $0.id == b.branchId }) { unique[i] = b }
            } else {
                firstAt[b.area.id] = unique.count
                unique.append(b)
            }
        }
        bottom = unique
        var order: [String: Int] = [:]
        for (i, b) in bottom.enumerated() { order[b.area.id] = i }
        var rows: [FocusRow] = bottom.map { b in
            let a = b.area
            let s = score(c, a)
            let w = importance(c, a)
            let gap = s.map { max(0, 10 - $0) } ?? 0
            var scoreChange: Double?
            if let s, let ps = score(prev, a) { scoreChange = s - ps }
            let urgency = Fading.urgency(a, at: now)
            return FocusRow(
                areaId: a.id,
                branchId: b.branchId,
                score: s,
                importance: w,
                priority: w * max(gap, urgency ?? 0),
                scoreChange: scoreChange,
                importanceChange: prev != nil ? w - importance(prev, a) : 0,
                hot: false,
                urgency: urgency
            )
        }
        rows.sort { x, y in
            if x.priority != y.priority { return x.priority > y.priority }
            if x.importance != y.importance { return x.importance > y.importance }
            return (order[x.areaId] ?? 0) < (order[y.areaId] ?? 0)
        }
        // Ratio-based: hot = within 80% of top priority, warm = within 60%.
        let top = rows.first?.priority ?? 0
        for i in rows.indices {
            rows[i].hot = rows[i].priority > 0 && rows[i].priority >= top * 0.8 - 1e-9
        }
        for i in rows.indices {
            rows[i].warm = !rows[i].hot && rows[i].priority > 0 && rows[i].priority >= top * 0.6 - 1e-9
        }
        // Inside an opened area the colours are still the whole wheel's: an area that is fine
        // compared with everything else stays blue, however it ranks among its siblings.
        if scopeId != nil {
            var whole: [String: FocusRow] = [:]
            for r in focus(c, prev, scope: nil, at: now) { whole[r.areaId] = r }
            for i in rows.indices {
                rows[i].hot = whole[rows[i].areaId]?.hot ?? false
                rows[i].warm = whole[rows[i].areaId]?.warm ?? false
            }
        }
        return rows
    }
}

// MARK: - Rule 10: insights

public enum Insight: Hashable, Sendable {
    case lowImportanceHighScore(areaId: String, score: Double, importance: Double)
    case importanceRoseScoreDidNot(areaId: String, fromImportance: Double, toImportance: Double, fromScore: Double, toScore: Double)

    public var areaId: String {
        switch self {
        case let .lowImportanceHighScore(areaId, _, _): return areaId
        case let .importanceRoseScoreDidNot(areaId, _, _, _, _): return areaId
        }
    }

    public var kind: String {
        switch self {
        case .lowImportanceHighScore: return "lowImportanceHighScore"
        case .importanceRoseScoreDidNot: return "importanceRoseScoreDidNot"
        }
    }
}

public extension AreaTree {
    /// "Worth noticing" notes for one level of the tree.
    func insights(_ c: CheckIn?, _ prev: CheckIn?, scope scopeId: String? = nil) -> [Insight] {
        guard let c else { return [] }
        var out: [Insight] = []
        for a in level(scopeId) {
            guard let s = score(c, a) else { continue }
            let w = importance(c, a)
            if w <= 2 && s >= 8 {
                out.append(.lowImportanceHighScore(areaId: a.id, score: s, importance: w))
            }
            if let prev {
                let pw = importance(prev, a)
                if let ps = score(prev, a), w > pw, s <= ps {
                    out.append(.importanceRoseScoreDidNot(areaId: a.id, fromImportance: pw, toImportance: w, fromScore: ps, toScore: s))
                }
            }
        }
        return out
    }
}

public extension AreaTree {
    /// The tree with only the bottom-level areas that pass `keep`, and the areas above them: an
    /// area left with no sub-areas goes too. Scores and wedge widths then come from what is left.
    func keeping(_ keep: (Area) -> Bool) -> AreaTree {
        var known: [String: Bool] = [:]
        func survives(_ a: Area, _ depth: Int) -> Bool {
            if let k = known[a.id] { return k }
            known[a.id] = false
            let kids = depth < maxDepth ? kidsOf(a.id) : []
            let r = kids.isEmpty ? keep(a) : kids.contains { survives($0, depth + 1) }
            known[a.id] = r
            return r
        }
        return AreaTree(areas.filter { survives($0, 0) })
    }
}
