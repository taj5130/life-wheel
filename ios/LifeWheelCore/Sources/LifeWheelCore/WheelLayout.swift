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
        /// One of the areas to focus on: drawn in coral.
        public let hot: Bool
        /// Next in line after those: drawn in soft coral.
        public var warm: Bool = false
        /// Its focus priority (`FocusRow.priority`): what its bar in "Where to focus" shows.
        public var priority: Double = 0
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
        public let importance: Double
        /// Holds at least one of the areas to focus on (its label is coral).
        public let hot: Bool
        public let hasKids: Bool
        public let slices: [Slice]
        public var id: String { areaId }
    }

    public enum LabelAnchor: Sendable { case start, middle, end }

    /// One line of a wheel label: part of the name, the score, or both ("career 6.7").
    public struct LabelLine: Hashable, Sendable {
        public let text: String
        /// The score, when it ends this line.
        public let value: String?
        /// Vertical centre of the line.
        public let y: Double
    }

    public struct Label: Hashable, Sendable {
        public let areaId: String
        public let x: Double
        /// Where the label is attached: R + 10 from the centre at the wedge's mid-angle.
        public let y: Double
        public let anchor: LabelAnchor
        /// -1 above the wheel, 1 below, 0 beside it: how the lines are stacked around `y`.
        public let vertical: Int
        /// The full name (not wrapped or truncated).
        public let name: String
        public let value: String
        public let hot: Bool
        /// The name wrapped onto at most two lines, the score after the last line or on a line of its own.
        public let lines: [LabelLine]
    }

    /// Width of a label text in points; `bold` is used for the score.
    public typealias Measure = (_ text: String, _ bold: Bool) -> Double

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
    /// The highest focus priority of any rated bottom-level area on the whole wheel, whatever
    /// level is shown: what a slice's length is measured against when the wheel shows priority, so
    /// opening an area keeps the scale.
    public let topPriority: Double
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

    /// `lineHeight` and `measure` describe the label font (the defaults approximate a 13 pt system font).
    public init(
        tree: AreaTree, checkIn c: CheckIn?, previous p: CheckIn?, scope scopeId: String?,
        width W: Double, height H: Double,
        lineHeight: Double = 16,
        measure: Measure = { WheelLayout.estimatedWidth($0, bold: $1) },
        labelRoom fixedRoom: Double? = nil
    ) {
        let cx = W / 2, cy = H / 2
        width = W
        height = H
        self.cx = cx
        self.cy = cy
        let level = tree.level(scopeId)
        levelCount = level.count
        let visible = level.filter { tree.importance(c, $0) > 0 }
        zeroAreas = level.filter { tree.importance(c, $0) == 0 }
        let totalImportance = visible.reduce(0.0) { $0 + tree.importance(c, $1) }
        let tw = totalImportance > 0 ? totalImportance : 1
        let labelRoom = fixedRoom ?? WheelLayout.labelRoom(width: W, wedges: visible.count)
        let R = max(70, min(W / 2 - labelRoom, H / 2 - 30))
        self.R = R
        r0 = R * 0.25
        centre = tree.scopeScore(c, scopeId)

        let focus = tree.focus(c, p, scope: scopeId)
        topPriority = (scopeId == nil ? focus : tree.focus(c, p, scope: nil))
            .filter { $0.score != nil }.map(\.priority).max() ?? 0
        let hotLeaves = Set(focus.filter { $0.hot }.map { $0.areaId })
        let hotWedges = Set(focus.filter { $0.hot }.map { $0.branchId })
        let warmLeaves = Set(focus.filter { $0.warm }.map { $0.areaId })
        var priorityOf: [String: Double] = [:]
        for row in focus { priorityOf[row.areaId] = row.priority }

        var wedges: [Wedge] = []
        var labels: [Label] = []
        var a = -Double.pi / 2
        for area in visible {
            let span = 2 * Double.pi * tree.importance(c, area) / tw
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
                let hot = hotLeaves.contains(l.area.id), warm = warmLeaves.contains(l.area.id)
                slices.append(Slice(leafId: l.area.id, label: label, start: start, end: end, score: tree.score(c, l.area), hot: hot, warm: warm, priority: priorityOf[l.area.id] ?? 0))
                b += sub
            }
            let hot = hotWedges.contains(area.id)
            wedges.append(Wedge(
                areaId: area.id, name: area.name, rawStart: rawStart, rawEnd: a, start: a0, end: a1, mid: m,
                score: s, previousScore: tree.score(p, area), importance: tree.importance(c, area),
                hot: hot, hasKids: tree.hasKids(area.id), slices: slices
            ))

            // Label outside at the mid-angle, R + 10 away: one line when it fits, else the name wraps,
            // and a word too long for the room is broken with a hyphen.
            let cs = cos(m), sn = sin(m)
            let anchor: LabelAnchor = abs(cs) < 0.25 ? .middle : cs > 0 ? .start : .end
            let lx = cx + (R + 10) * cs
            let ly = cy + (R + 10) * sn
            let value = Format.score(s)
            let room: Double
            switch anchor {
            case .middle: room = min(W - 8, 2 * min(lx, W - lx) - 8)
            case .start: room = W - lx - 4
            case .end: room = lx - 4
            }
            let vertical = sn > 0.6 ? 1 : sn < -0.6 ? -1 : 0
            let parts = WheelLayout.labelLines(name: area.name, value: value, room: room, measure: measure)
            let n = Double(parts.count)
            var lines: [LabelLine] = []
            for (i, part) in parts.enumerated() {
                let k = Double(i)
                let y: Double
                switch vertical {
                case 1: y = ly + lineHeight * (k + 0.5) // below the wheel: hang down from ly
                case -1: y = ly - lineHeight * (n - k - 0.5) // above: sit on ly
                default: y = ly + lineHeight * (k - (n - 1) / 2) // beside: centred on ly
                }
                lines.append(LabelLine(text: part.text, value: part.value, y: y))
            }
            labels.append(Label(
                areaId: area.id, x: lx, y: ly, anchor: anchor, vertical: vertical,
                name: area.name, value: value, hot: hot, lines: lines
            ))
        }
        self.wedges = wedges
        self.labels = labels
    }

    /// Room left beside the wheel for labels (spec section 5): 128 wide, and when narrow (under 520)
    /// 100 for up to 4 wedges, else 56.
    public static func labelRoom(width W: Double, wedges: Int) -> Double {
        W < 520 ? (wedges <= 4 ? 100 : 56) : 128
    }

    /// A rough width for a 13 pt system font, for tests and callers that cannot measure text.
    public static func estimatedWidth(_ s: String, bold: Bool) -> Double {
        Double(s.count) * (bold ? 7.6 : 7.0)
    }

    /// A label line before it is placed: some text and, on the last line, the score.
    public struct LabelPart: Hashable, Sendable {
        public let text: String
        public let value: String?
        public init(_ text: String, _ value: String? = nil) {
            self.text = text
            self.value = value
        }
    }

    /// Fit "name score" into `room` points: one line if it fits; else the name wrapped by words onto
    /// at most four lines, a word wider than the room broken with a hyphen (only a name longer than
    /// four lines is truncated with "…"), with the score after the last line if it fits there, or on
    /// a line of its own.
    public static func labelLines(name: String, value: String, room: Double, measure: Measure) -> [LabelPart] {
        let wS = measure(" " + value, true)
        if measure(name, false) + wS <= room { return [LabelPart(name, value)] }

        var lines: [String] = []
        var cur = ""
        for word in name.split(whereSeparator: { $0.isWhitespace }).map(String.init) {
            if measure(word, false) <= room {
                let next = cur.isEmpty ? word : cur + " " + word
                if cur.isEmpty || measure(next, false) <= room {
                    cur = next
                } else {
                    lines.append(cur)
                    cur = word
                }
                continue
            }
            // Too wide on its own: start it on a new line and break it with hyphens.
            if !cur.isEmpty { lines.append(cur) }
            var rest = Substring(word)
            while measure(String(rest), false) > room && rest.count > 3 {
                var k = rest.count - 2 // leave at least two letters for the next line
                while k > 2 && measure(String(rest.prefix(k)) + "-", false) > room { k -= 1 }
                k = syllableBreak(String(rest), before: k) ?? k
                lines.append(String(rest.prefix(k)) + "-")
                rest = rest.dropFirst(k)
            }
            cur = String(rest)
        }
        if !cur.isEmpty { lines.append(cur) }
        if lines.isEmpty { return [LabelPart("", value)] }

        var out = Array(lines.prefix(4))
        if lines.count > 4 { out[3] = lines[3...].joined(separator: " ") }
        for i in out.indices where measure(out[i], false) > room {
            var t = out[i]
            while t.count > 1 && measure(trimmedEnd(t) + "…", false) > room { t.removeLast() }
            out[i] = trimmedEnd(t) + "…"
        }

        var parts = out.map { LabelPart($0) }
        let last = out[out.count - 1]
        if measure(last, false) + wS <= room {
            parts[parts.count - 1] = LabelPart(last, value)
        } else {
            parts.append(LabelPart("", value))
        }
        return parts
    }

    /// Where the language's hyphenation rules would break `word`, at or before `limit` characters
    /// and after at least two; nil when there is no such place.
    static func syllableBreak(_ word: String, before limit: Int) -> Int? {
        #if canImport(CoreFoundation) && canImport(Darwin)
        let cf = word as CFString
        let length = CFStringGetLength(cf)
        guard limit > 2, limit < length else { return nil }
        let locale = CFLocaleCopyCurrent()
        let at = CFStringGetHyphenationLocationBeforeIndex(
            cf, limit + 1, CFRange(location: 0, length: length), 0, locale, nil)
        return at != kCFNotFound && at >= 2 && at <= limit ? at : nil
        #else
        return nil
        #endif
    }

    private static func trimmedEnd(_ s: String) -> String {
        var t = s
        while t.last?.isWhitespace == true { t.removeLast() }
        return t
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
