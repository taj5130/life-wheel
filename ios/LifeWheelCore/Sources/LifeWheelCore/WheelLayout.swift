import Foundation

/// Geometry of the wheel for one level (spec section 5), independent of any UI framework.
/// Angles are in radians in screen coordinates (y down): -π/2 is 12 o'clock and angles grow clockwise.
public struct WheelLayout: Sendable {
    public struct Slice: Hashable, Sendable {
        public let leafId: String
        /// "Health & body › Sleep › Consistent bedtime" (or just the wedge name).
        public let label: String
        public let start: Double
        public let end: Double
        public let score: Double?
    }

    public struct Wedge: Hashable, Sendable, Identifiable {
        public let areaId: String
        public let name: String
        /// The wedge's full angular range, before gaps (used for hit testing).
        public let rawStart: Double
        public let rawEnd: Double
        /// The drawn range, after the edge gaps.
        public let start: Double
        public let end: Double
        public let mid: Double
        public let score: Double?
        public let previousScore: Double?
        public let importance: Int
        public let hot: Bool
        public let hasKids: Bool
        public let slices: [Slice]
        public var id: String { areaId }
    }

    public enum LabelAnchor: Sendable { case start, middle, end }

    public struct Label: Hashable, Sendable {
        public let areaId: String
        public let x: Double
        public let y: Double
        public let anchor: LabelAnchor
        /// -1 above the wheel, 1 below, 0 beside it: how to anchor the text vertically.
        public let vertical: Int
        public let name: String
        public let value: String
        public let hot: Bool
    }

    public let width: Double
    public let height: Double
    public let cx: Double
    public let cy: Double
    /// Outer radius (score 10).
    public let R: Double
    /// Inner hole radius.
    public let r0: Double
    public let wedges: [Wedge]
    public let labels: [Label]
    /// Areas at this level left off the wheel at importance 0.
    public let zeroAreas: [Area]
    /// All areas at this level (to tell "no areas" from "all at importance 0").
    public let levelCount: Int
    /// Centre value: overall, or the scope area's score.
    public let centre: Double?

    /// Radius for a score.
    public func radius(_ v: Double) -> Double {
        r0 + (R - r0) * min(10, max(0, v)) / 10
    }

    /// Grid circles at 2, 4, 6, 8, 10.
    public var gridRadii: [Double] { [2.0, 4, 6, 8, 10].map(radius) }

    public init(tree: AreaTree, checkIn c: CheckIn?, previous p: CheckIn?, scope scopeId: String?, width W: Double, height H: Double) {
        let cx = W / 2, cy = H / 2
        width = W
        height = H
        self.cx = cx
        self.cy = cy
        let level = tree.level(scopeId)
        levelCount = level.count
        let visible = level.filter { tree.importance(c, $0) > 0 }
        zeroAreas = level.filter { tree.importance(c, $0) == 0 }
        let totalImportance = Double(visible.reduce(0) { $0 + tree.importance(c, $1) })
        let tw = totalImportance > 0 ? totalImportance : 1
        let narrow = W < 520
        let labelRoom: Double = narrow ? (visible.count <= 4 ? 100 : 56) : 128
        let R = max(70, min(W / 2 - labelRoom, H / 2 - 30))
        self.R = R
        r0 = R * 0.25
        centre = tree.scopeScore(c, scopeId)

        let focus = tree.focus(c, p, scope: scopeId)
        let hotIds = Set(focus.filter { $0.hot }.map { $0.areaId })

        var wedges: [Wedge] = []
        var labels: [Label] = []
        var a = -Double.pi / 2
        for area in visible {
            let span = 2 * Double.pi * Double(tree.importance(c, area)) / tw
            let gp = min(0.025, span * 0.08)
            let a0 = a + gp, a1 = a + span - gp, m = a + span / 2
            let rawStart = a
            a += span
            let s = tree.score(c, area)
            var slices: [Slice] = []
            var b = a0
            for l in tree.leaves(c, area) {
                let sub = (a1 - a0) * l.share
                let gk = min(0.007, sub * 0.12)
                let start = b + (b > a0 ? gk : 0)
                let end = b + sub - (b + sub < a1 - 1e-6 ? gk : 0)
                let label = l.area.id == area.id
                    ? area.name
                    : ([area.name] + tree.pathNames(from: area.id, to: l.area.id)).joined(separator: " › ")
                slices.append(Slice(leafId: l.area.id, label: label, start: start, end: end, score: tree.score(c, l.area)))
                b += sub
            }
            let hot = hotIds.contains(area.id)
            wedges.append(Wedge(
                areaId: area.id, name: area.name, rawStart: rawStart, rawEnd: a, start: a0, end: a1, mid: m,
                score: s, previousScore: tree.score(p, area), importance: tree.importance(c, area),
                hot: hot, hasKids: tree.hasKids(area.id), slices: slices
            ))

            // Label outside at the mid-angle, R + 10 away; truncated like the web app.
            let cs = cos(m), sn = sin(m)
            let anchor: LabelAnchor = abs(cs) < 0.25 ? .middle : cs > 0 ? .start : .end
            let lx = cx + (R + 10) * cs
            let ly = cy + (R + 10) * sn
            let value = Format.score(s)
            let room: Double
            switch anchor {
            case .middle: room = W - 8
            case .start: room = W - lx - 6
            case .end: room = lx - 6
            }
            let maxChars = max(3, min(18, Int(((room - 14 - Double(value.count) * 8) / 7.6).rounded(.down))))
            labels.append(Label(
                areaId: area.id, x: lx, y: ly, anchor: anchor,
                vertical: sn > 0.6 ? 1 : sn < -0.6 ? -1 : 0,
                name: WheelLayout.truncate(area.name, to: maxChars), value: value, hot: hot
            ))
        }
        self.wedges = wedges
        self.labels = labels
    }

    /// Truncate with "…" to at most `n` characters.
    public static func truncate(_ s: String, to n: Int) -> String {
        guard s.count > n, n >= 2 else { return s }
        return String(s.prefix(n - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// The wedge under a point, or nil. Points in the hole, or beyond the labels, miss.
    public func hitTest(x: Double, y: Double, slack: Double = 24) -> Wedge? {
        let dx = x - cx, dy = y - cy
        let r = (dx * dx + dy * dy).squareRoot()
        guard r >= r0, r <= R + slack else { return nil }
        var angle = atan2(dy, dx)
        if angle < -Double.pi / 2 { angle += 2 * Double.pi }
        return wedges.first { angle >= $0.rawStart && angle < $0.rawEnd }
    }
}
