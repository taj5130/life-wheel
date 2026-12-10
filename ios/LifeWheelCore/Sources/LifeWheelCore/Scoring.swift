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
        self.areas = active
        self.byId = byId
        self.tops = tops
        self.kids = kids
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

    /// Names from below `ancestor` down to `node` (exclusive of the ancestor).
    public func pathNames(from ancestorId: String, to nodeId: String) -> [String] {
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

    /// All descendants of `id`, depth first.
    public func descendants(of id: String) -> [Area] {
        var out: [Area] = []
        func walk(_ pid: String, _ depth: Int) {
            guard depth < maxDepth else { return }
            for k in kidsOf(pid) {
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
        func walk(_ list: [Area], _ depth: Int) {
            guard depth < maxDepth else { return }
            for a in list {
                out.append(TreeRow(area: a, depth: depth))
                walk(kidsOf(a.id), depth + 1)
            }
        }
        if let rootId { walk(kidsOf(rootId), 1) } else { walk(tops, 0) }
        return out
    }
}

/// One row of a flattened tree.
public struct TreeRow: Identifiable, Hashable, Sendable {
    public let area: Area
    public let depth: Int
    public var id: String { area.id }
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

/// How many rows are highlighted ("hot") when n rows are ranked.
public func nHot(_ n: Int) -> Int { min(3, (n + 2) / 3) }

public extension AreaTree {
    /// Where to focus: the bottom-level areas under the scope (the whole tree when nil), each ranked
    /// by its own importance × distance from 10, wherever it sits.
    func focus(_ c: CheckIn?, _ prev: CheckIn?, scope scopeId: String? = nil) -> [FocusRow] {
        var bottom: [(area: Area, branchId: String)] = []
        func walk(_ list: [Area], _ branchId: String?, _ depth: Int) {
            for a in list {
                let kids = depth < maxDepth ? kidsOf(a.id) : []
                if kids.isEmpty { bottom.append((a, branchId ?? a.id)) } else { walk(kids, branchId ?? a.id, depth + 1) }
            }
        }
        walk(level(scopeId), nil, 0)
        var order: [String: Int] = [:]
        for (i, b) in bottom.enumerated() { order[b.area.id] = i }
        var rows: [FocusRow] = bottom.map { b in
            let a = b.area
            let s = score(c, a)
            let w = importance(c, a)
            let gap = s.map { max(0, 10 - $0) } ?? 0
            var scoreChange: Double?
            if let s, let ps = score(prev, a) { scoreChange = s - ps }
            return FocusRow(
                areaId: a.id,
                branchId: b.branchId,
                score: s,
                importance: w,
                priority: w * gap,
                scoreChange: scoreChange,
                importanceChange: prev != nil ? w - importance(prev, a) : 0,
                hot: false
            )
        }
        rows.sort { x, y in
            if x.priority != y.priority { return x.priority > y.priority }
            if x.importance != y.importance { return x.importance > y.importance }
            return (order[x.areaId] ?? 0) < (order[y.areaId] ?? 0)
        }
        // The first nHot rows, plus any row tied with the last of them, so a tie never splits on
        // tree order.
        let n = nHot(rows.count)
        let cut = n > 0 ? rows[n - 1].priority : .infinity
        for i in rows.indices {
            rows[i].hot = rows[i].priority > 0 && rows[i].priority >= cut - 1e-9
        }
        // "Warm": the next nHot rows after the hot ones, ties at their cutoff included.
        let h = rows.filter(\.hot).count
        let last = min(h + n, rows.count) - 1
        let cut2 = h > 0 && last >= h ? rows[last].priority : .infinity
        for i in rows.indices {
            rows[i].warm = !rows[i].hot && rows[i].priority > 0 && rows[i].priority >= cut2 - 1e-9
        }
        // Inside an opened area the colours are still the whole wheel's: an area that is fine
        // compared with everything else stays blue, however it ranks among its siblings.
        if scopeId != nil {
            var whole: [String: FocusRow] = [:]
            for r in focus(c, prev, scope: nil) { whole[r.areaId] = r }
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
