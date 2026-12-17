import LifeWheelCore
import SwiftUI
import UIKit

/// The wheel for one level (spec section 5), drawn with Canvas from `WheelLayout`.
/// Tapping a wedge that has sub-areas calls `onDrill`; tapping the centre of an opened area calls
/// `onDrill` with its parent (nil for all areas). When the scope changes the wheel stays where
/// it is and morphs: going in, the opened wedge opens out to fill the circle; going out, it folds back.
struct WheelView: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let previous: CheckIn?
    /// The way down to the level shown, top level first (empty = all areas).
    let route: [String]
    var onDrill: ((String?) -> Void)?
    /// Called with a wedge that has no sub-areas when it is tapped (see `onOpen`).
    private var openAction: ((String) -> Void)?
    /// False draws the wheel alone, filling the frame (the colour preview in Data).
    var showLabels = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.wheelDimmed) private var dimmed
    @State private var grown = false
    /// The route the wheel last came to rest on; differs from `route` while it moves.
    @State private var settled: [String]
    /// Animated towards `base + 1` during a move; the move's progress is `tick - base`.
    @State private var tick: Double = 0
    @State private var base: Double = 0

    init(tree: AreaTree, checkIn: CheckIn?, previous: CheckIn?, route: [String],
         showLabels: Bool = true, onDrill: ((String?) -> Void)? = nil) {
        self.tree = tree
        self.checkIn = checkIn
        self.previous = previous
        self.route = route
        self.showLabels = showLabels
        self.onDrill = onDrill
        _settled = State(initialValue: route)
    }

    /// Tapping a wedge that has no sub-areas calls `action` with its area.
    func onOpen(_ action: @escaping (String) -> Void) -> WheelView {
        var copy = self
        copy.openAction = action
        return copy
    }

    /// One level, reached by its own parents.
    init(tree: AreaTree, checkIn: CheckIn?, previous: CheckIn?, scope: String?,
         showLabels: Bool = true, onDrill: ((String?) -> Void)? = nil) {
        self.init(tree: tree, checkIn: checkIn, previous: previous,
                  route: scope.map { tree.path(to: $0).map(\.id) } ?? [],
                  showLabels: showLabels, onDrill: onDrill)
    }

    private var scope: String? { route.last }

    var body: some View {
        // Read here so picking a colour or fill in Data › Colours redraws the Canvas layers below.
        let picks = PaletteStore.shared.picks
        let fill = PaletteStore.shared.fill
        let colouring = PaletteStore.shared.colouring
        let length = PaletteStore.shared.length
        GeometryReader { geo in
            let _ = (picks, fill, colouring, length, dimmed)
            let layout = layout(scope, geo.size)
            Group {
                if settled != route, let morph = morph(from: settled, to: route, size: geo.size) {
                    WheelMorph(morph: morph, tick: tick, base: base, showLabels: showLabels)
                } else {
                    still(layout)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilitySummary(layout))
            .accessibilityActions {
                if let title = upTitle { Button(title) { onDrill?(parent) } }
            }
            .accessibilityChildren {
                ForEach(layout.wedges) { wedge in
                    Rectangle()
                        .accessibilityLabel(wedgeDescription(wedge))
                        .accessibilityAddTraits(wedge.hasKids || openAction != nil ? .isButton : [])
                        .accessibilityHint(wedge.hasKids ? "Shows its sub-areas" : openAction != nil ? "Opens it" : "")
                        .accessibilityAction {
                            if wedge.hasKids { onDrill?(wedge.areaId) } else { openAction?(wedge.areaId) }
                        }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear {
            guard !grown else { return }
            if reduceMotion {
                grown = true
            } else {
                withAnimation(.easeOut(duration: 0.7)) { grown = true }
            }
        }
        .onChange(of: route) { old, new in
            // A move that is cut short restarts from where it was heading.
            settled = old
            base = tick
            if reduceMotion {
                settled = new
                return
            }
            withAnimation(.timingCurve(0.45, 0, 0.2, 1, duration: 0.6)) {
                tick = base + 1
            } completion: {
                guard route == new else { return }
                settled = new
                base = tick
            }
        }
    }

    /// Every level is laid out with the top level's label room, so the wheel keeps its size when you
    /// open an area; a word too long for the room beside it is broken with a hyphen.
    private func layout(_ s: String?, _ size: CGSize) -> WheelLayout {
        let top = tree.level(nil).filter { tree.importance(checkIn, $0) > 0 }.count
        return WheelLayout(
            tree: tree, checkIn: checkIn, previous: previous, scope: s,
            width: Double(size.width), height: Double(size.height),
            lineHeight: showLabels ? WheelPainter.labelLineHeight() : 0,
            measure: { text, bold in showLabels ? WheelPainter.labelWidth(text, bold: bold) : 0 },
            // Without labels there is nothing to leave room for beside the wheel.
            labelRoom: showLabels ? WheelLayout.labelRoom(width: Double(size.width), wedges: top) : 16
        )
    }

    /// The wheel at rest.
    private func still(_ layout: WheelLayout) -> some View {
        ZStack {
            Canvas { context, _ in
                WheelPainter.drawBase(context, layout)
            }
            Canvas { context, _ in
                WheelPainter.drawWedges(context, layout)
            }
            .scaleEffect(grown ? 1 : 0.3)
            Canvas { context, _ in
                WheelPainter.drawOverlay(context, layout, labels: showLabels)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            let x = Double(location.x), y = Double(location.y)
            if scope != nil, hypot(x - layout.cx, y - layout.cy) <= layout.r0 {
                onDrill?(parent) // the centre: back up a level
            } else if let wedge = layout.hitTest(x: x, y: y) {
                if wedge.hasKids { onDrill?(wedge.areaId) } else { openAction?(wedge.areaId) }
            }
        }
    }

    /// The level above the open one, the way you came: an area, or nil for all areas.
    private var parent: String? {
        route.dropLast().last
    }

    /// "Back to Health & body" / "Back to all areas"; nil at the top level.
    private var upTitle: String? {
        guard scope != nil else { return nil }
        return "Back to " + (parent.flatMap { tree.byId[$0]?.name } ?? "all areas")
    }

    /// The two levels of a move and how they fit together: `inner` is a level inside one wedge (or
    /// sub-area) of `outer`. Nil when neither level holds the other.
    private func morph(from: [String], to: [String], size: CGSize) -> WheelMorph.Morph? {
        let zoomingIn = to.count > from.count
        let (short, long) = zoomingIn ? (from, to) : (to, from)
        guard long.count > short.count, long.starts(with: short), let innerId = long.last else { return nil }
        // The wedge of the outer level the move goes through. A linked area's leaves can sit in
        // more than one wedge; only this one's open out.
        let via = long[short.count]
        let outer = layout(short.last, size)
        let inner = layout(innerId, size)
        // The leaves under the inner level are slices of both wheels: that is what morphs.
        let innerLeaves = Set(inner.wedges.flatMap(\.slices).map(\.leafId))
        guard !innerLeaves.isEmpty,
              let wedge = outer.wedges.first(where: { $0.areaId == via }),
              wedge.slices.contains(where: { innerLeaves.contains($0.leafId) }) else { return nil }
        return WheelMorph.Morph(outer: outer, inner: inner, innerLeaves: innerLeaves, via: via, zoomingIn: zoomingIn)
    }

    private func accessibilitySummary(_ layout: WheelLayout) -> String {
        if layout.wedges.isEmpty { return "Life wheel, nothing to show yet" }
        return "Life wheel, weighted score \(Format.overall(layout.centre))"
    }

    private func wedgeDescription(_ w: WheelLayout.Wedge) -> String {
        var parts = ["\(w.name): score \(Format.score(w.score)), importance \(Format.importance(w.importance))"]
        if let p = w.previousScore { parts.append("previous \(Format.score(p))") }
        if w.hot { parts.append("needs focus") }
        if w.hasKids { parts.append("has sub-areas") }
        return parts.joined(separator: ", ")
    }
}

/// One frame of a move between two levels. `p` runs 0 (the outer level) to 1 (the inner one).
/// Every leaf under the inner level is a slice in both wheels, so each slides and widens from where
/// it is in the outer wheel to where it is in the inner one; the inner wedges' backgrounds do the same.
/// Everything else in the outer wheel is squeezed into the space left over until it is gone. Only
/// the labels, previous-check-in arcs and centre number cross-fade.
private struct WheelMorph: View, Animatable {
    struct Morph {
        let outer: WheelLayout
        let inner: WheelLayout
        let innerLeaves: Set<String>
        /// The outer wedge that opens out (or folds back into).
        let via: String
        let zoomingIn: Bool
    }

    let morph: Morph
    var tick: Double
    let base: Double
    let showLabels: Bool

    var animatableData: Double {
        get { tick }
        set { tick = newValue }
    }

    var body: some View {
        let t = min(1, max(0, tick - base))
        let p = morph.zoomingIn ? t : 1 - t
        Canvas { context, _ in draw(context, p) }
            .allowsHitTesting(false)
    }

    private func draw(_ context: GraphicsContext, _ p: Double) {
        let o = morph.outer, i = morph.inner
        let centre = CGPoint(x: o.cx, y: o.cy)
        let R = o.R + (i.R - o.R) * p
        let k = R / o.R
        let paint = WheelPainter.SlicePaint(context.environment)
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * p }

        let outerSlices = o.wedges.flatMap(\.slices)
        let viaSlices = o.wedges.first { $0.areaId == morph.via }?.slices ?? []
        let moving = viaSlices.filter { morph.innerLeaves.contains($0.leafId) }
        var innerById: [String: WheelLayout.Slice] = [:]
        for s in i.wedges.flatMap(\.slices) { innerById[s.leafId] = s }

        // Where the moving part sits in each wheel; the inner angles are turned by whole circles so
        // the move takes the short way round.
        let s0 = moving.map(\.start).min() ?? 0, s1 = moving.map(\.end).max() ?? 0
        let t0 = i.wedges.first?.start ?? 0, t1 = i.wedges.last?.end ?? 0
        let turn = 2 * Double.pi * (((s0 + s1) / 2 - (t0 + t1) / 2) / (2 * .pi)).rounded()
        let start = lerp(s0, t0 + turn), end = lerp(s1, t1 + turn)

        // Everything else in the outer wheel: squeezed into what is left of the circle (less the
        // inner wheel's own gap at 12 o'clock, opening as it goes), shrinking to nothing.
        let restOut = 2 * Double.pi - (s1 - s0)
        let finalGap = 2 * Double.pi - (t1 - t0)
        let restNow = max(0, start + 2 * .pi - end - finalGap * p)
        func squeeze(_ a: Double) -> Double {
            var b = a
            while b < s1 - 1e-9 { b += 2 * .pi }
            while b > s1 + restOut + 1e-9 { b -= 2 * .pi }
            return end + (b - s1) / max(restOut, 1e-9) * restNow
        }
        func outside(_ a0: Double, _ a1: Double) -> Bool { a1 <= s0 + 1e-9 || a0 >= s1 - 1e-9 }

        // Grid at the current size.
        for v in [2.0, 4, 6, 8, 10] {
            context.stroke(WheelPainter.circle(o, r: o.radius(v) * k), with: .color(Palette.line), lineWidth: 1)
        }

        // Backgrounds: the outer wedges' parts outside the moving range, squeezed, and the inner
        // wedges, each growing from the range its leaves cover in the outer wheel.
        let bg = GraphicsContext.Shading.color(Palette.pet.opacity(0.07))
        for w in o.wedges {
            for (a0, a1) in [(w.start, min(w.end, s0)), (max(w.start, s1), w.end)] where a1 - a0 > 1e-6 {
                let b0 = squeeze(a0), b1 = squeeze(a1)
                if b1 - b0 > 1e-4 { context.fill(WheelPainter.sector(o, ri: o.r0 * k, ro: R, a0: b0, a1: b1), with: bg) }
            }
        }
        for w in i.wedges {
            let ids = Set(w.slices.map(\.leafId))
            let from = moving.filter { ids.contains($0.leafId) }
            guard let f0 = from.map(\.start).min(), let f1 = from.map(\.end).max() else { continue }
            context.fill(WheelPainter.sector(o, ri: o.r0 * k, ro: R, a0: lerp(f0, w.start + turn), a1: lerp(f1, w.end + turn)), with: bg)
        }

        // Slices.
        var drawn: [(WheelLayout.Slice, Double, Double)] = []
        let length = WheelPainter.SliceLength(o)
        for s in outerSlices where length.value(s) != nil {
            if let t = innerById[s.leafId], moving.contains(s) {
                drawn.append((s, lerp(s.start, t.start + turn), lerp(s.end, t.end + turn)))
            } else if outside(s.start, s.end) {
                let a0 = squeeze(s.start), a1 = squeeze(s.end)
                if a1 - a0 > 1e-4 { drawn.append((s, a0, a1)) }
            }
        }
        for (s, a0, a1) in drawn {
            let ro = o.radius(length.value(s) ?? 0) * k
            context.fill(WheelPainter.sector(o, ri: o.r0 * k, ro: ro, a0: a0, a1: a1),
                         with: paint.shading(s, centre: centre, r0: o.r0 * k, R: R))
        }

        // Hub, labels and previous-check-in arcs: the outer level's fade out over the first 40%,
        // the inner level's fade in over the last 40%.
        context.fill(WheelPainter.circle(o, r: max(0, o.r0 * k - 2)), with: .color(Palette.bg))
        if p < 0.4 {
            var c = context
            c.opacity = 1 - p / 0.4
            WheelPainter.drawOverlay(c, o, labels: showLabels)
        }
        if p > 0.6 {
            var c = context
            c.opacity = (p - 0.6) / 0.4
            WheelPainter.drawOverlay(c, i, labels: showLabels)
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return WheelView(tree: model.tree, checkIn: model.latest, previous: model.wheelPrevious, scope: nil)
        .padding()
}
