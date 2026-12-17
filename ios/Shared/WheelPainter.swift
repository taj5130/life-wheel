import LifeWheelCore
import SwiftUI
import UIKit

/// Canvas drawing for `WheelView`. Angles follow `WheelLayout`: -π/2 is 12 o'clock, clockwise.
enum WheelPainter {
    /// Wheel labels use the footnote style (as drawn below), so they follow Dynamic Type.
    static func labelWidth(_ text: String, bold: Bool) -> Double {
        let base = UIFont.preferredFont(forTextStyle: .footnote)
        let font = bold ? UIFont.systemFont(ofSize: base.pointSize, weight: .bold) : base
        return Double(ceil((text as NSString).size(withAttributes: [.font: font]).width))
    }

    static func labelLineHeight() -> Double {
        Double(ceil(UIFont.preferredFont(forTextStyle: .footnote).lineHeight))
    }

    static func point(_ l: WheelLayout, _ r: Double, _ a: Double) -> CGPoint {
        CGPoint(x: l.cx + r * cos(a), y: l.cy + r * sin(a))
    }

    /// An annular sector from `a0` to `a1` (clockwise on screen) between radii `ri` and `ro`.
    static func sector(_ l: WheelLayout, ri: Double, ro: Double, a0: Double, a1: Double) -> Path {
        let c = CGPoint(x: l.cx, y: l.cy)
        var p = Path()
        p.move(to: point(l, ri, a0))
        p.addLine(to: point(l, ro, a0))
        // In SwiftUI's y-down space, clockwise: false sweeps towards increasing angles, which is
        // clockwise on screen.
        p.addArc(center: c, radius: ro, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        p.addLine(to: point(l, ri, a1))
        p.addArc(center: c, radius: ri, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
        p.closeSubpath()
        return p
    }

    static func arc(_ l: WheelLayout, r: Double, a0: Double, a1: Double) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: l.cx, y: l.cy), radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        return p
    }

    static func circle(_ l: WheelLayout, r: Double) -> Path {
        Path(ellipseIn: CGRect(x: l.cx - r, y: l.cy - r, width: 2 * r, height: 2 * r))
    }

    /// Grid circles and the full-radius background of each wedge.
    static func drawBase(_ context: GraphicsContext, _ l: WheelLayout) {
        for r in l.gridRadii {
            context.stroke(circle(l, r: r), with: .color(Palette.line), lineWidth: 1)
        }
        for w in l.wedges {
            context.fill(sector(l, ri: l.r0, ro: l.R, a0: w.start, a1: w.end), with: .color(Palette.pet.opacity(0.07)))
        }
    }

    /// How far out a slice reaches, on the 0–10 scale of `WheelLayout.radius`: its score, or with
    /// length set to Priority, its focus priority against the top one on the whole wheel
    /// (`WheelLayout.topPriority`), so that slice reaches the rim and opening an area keeps the
    /// scale. `nil` draws nothing.
    struct SliceLength {
        private let byPriority: Bool
        private let top: Double

        init(_ l: WheelLayout) {
            byPriority = PaletteStore.shared.length == .priority
            top = l.topPriority
        }

        func value(_ s: WheelLayout.Slice) -> Double? {
            guard let v = s.score, s.end > s.start else { return nil }
            let len = byPriority ? (top > 0 ? 10 * s.priority / top : 0) : v
            return len > 0 ? len : nil
        }
    }

    /// One filled sector per leaf slice, radius by the leaf's score (or priority, see `SliceLength`).
    static func drawWedges(_ context: GraphicsContext, _ l: WheelLayout) {
        let paint = SlicePaint(context.environment)
        let length = SliceLength(l)
        let centre = CGPoint(x: l.cx, y: l.cy)
        for w in l.wedges {
            for s in w.slices {
                guard let v = length.value(s) else { continue }
                context.fill(sector(l, ri: l.r0, ro: l.radius(v), a0: s.start, a1: s.end),
                             with: paint.shading(s, centre: centre, r0: l.r0, R: l.R))
            }
        }
    }

    /// The colour of a point on the By score scale.
    static func color(of stop: ScaleStop) -> Color {
        if let role = stop.role { return Palette.color(role) }
        return Palette.color(hex: stop.hex ?? 0)
    }

    /// Your By score colour scale (Data › Colours) as a 0–10 gradient.
    static func scoreGradient(_ stops: [ScaleStop] = PaletteStore.shared.scale) -> Gradient {
        Gradient(stops: stops.map { .init(color: color(of: $0), location: min(1, max(0, $0.score / 10))) })
    }

    /// The colour for a score on your colour scale, blended between the points either side of it.
    /// Below the first point or above the last it is that point's colour. Follows light and dark mode.
    static func scoreColor(_ v: Double?, stops: [ScaleStop] = PaletteStore.shared.scale) -> Color {
        let v = min(10, max(0, v ?? 0))
        let colors = stops.map { color(of: $0) }
        return Color(uiColor: UIColor { traits in
            func rgb(_ i: Int) -> (CGFloat, CGFloat, CGFloat) {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                UIColor(colors[i]).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
                return (r, g, b)
            }
            guard let first = stops.first, let last = stops.last else { return .gray }
            if v <= first.score { let c = rgb(0); return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1) }
            if v >= last.score { let c = rgb(stops.count - 1); return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1) }
            let i = stops.lastIndex { $0.score <= v } ?? 0
            let span = stops[i + 1].score - stops[i].score
            let k = span > 0 ? CGFloat((v - stops[i].score) / span) : 0
            let x = rgb(i), y = rgb(i + 1)
            return UIColor(red: x.0 + (y.0 - x.0) * k, green: x.1 + (y.1 - x.1) * k,
                           blue: x.2 + (y.2 - x.2) * k, alpha: 1)
        })
    }

    /// The colour of a slice or focus-list bar in the chosen `WheelFill`: one of the three colours by
    /// focus ranking (solid), or the gradient's colour at its score (by score).
    static func fillColor(score: Double?, hot: Bool, warm: Bool) -> Color {
        switch PaletteStore.shared.fill {
        case .solid: hot ? Palette.acc : warm ? Palette.accSoft : Palette.fine
        case .gradient: scoreColor(score)
        }
    }

    /// The highest focus priority there can be: importance 5 × a score 10 below the top.
    static let mostPriority = 50.0

    /// The colour of a "Where to focus" bar, which shows priority. Solid: by focus ranking. By score:
    /// your scale turned around and stretched to 0–50, so a point at score s sits at priority
    /// (10 − s) × 5 — Focus now at 50, Worth working on too at 40, Fine at 0 by default.
    static func focusColor(priority: Double, hot: Bool, warm: Bool) -> Color {
        switch PaletteStore.shared.fill {
        case .solid: hot ? Palette.acc : warm ? Palette.accSoft : Palette.fine
        case .gradient: scoreColor(10 - min(mostPriority, max(0, priority)) / (mostPriority / 10))
        }
    }

    /// The fill for a slice: one flat colour (see `fillColor`), or with the wheel set to Priority,
    /// the colour of its bar in "Where to focus" (see `focusColor`).
    struct SlicePaint {
        private let dimmed: Set<String>

        init(_ env: EnvironmentValues) { dimmed = env.wheelDimmed }

        func shading(_ s: WheelLayout.Slice, centre: CGPoint, r0: Double, R: Double) -> GraphicsContext.Shading {
            if dimmed.contains(s.leafId) { return .color(Palette.mut.opacity(0.22)) }
            return PaletteStore.shared.colouring == .priority
                ? .color(WheelPainter.focusColor(priority: s.priority, hot: s.hot, warm: s.warm))
                : .color(WheelPainter.fillColor(score: s.score, hot: s.hot, warm: s.warm))
        }
    }

    /// Labels and the centre.
    static func drawOverlay(_ context: GraphicsContext, _ l: WheelLayout, labels: Bool = true) {
        for label in labels ? l.labels : [] {
            let x: CGFloat
            switch label.anchor {
            case .start: x = 0
            case .middle: x = 0.5
            case .end: x = 1
            }
            // The name wraps onto up to four lines (WheelLayout.labelLines); each line is drawn
            // centred on its own y.
            for line in label.lines {
                var run = AttributedString(line.text)
                run.foregroundColor = Palette.ink
                if let v = line.value {
                    var value = AttributedString(line.text.isEmpty ? v : " " + v)
                    value.foregroundColor = Palette.ink
                    value.inlinePresentationIntent = .stronglyEmphasized
                    run += value
                }
                context.draw(Text(run).font(.footnote), at: CGPoint(x: label.x, y: line.y), anchor: UnitPoint(x: x, y: 0.5))
            }
        }

        let centre = CGPoint(x: l.cx, y: l.cy)
        if l.wedges.isEmpty {
            let message = l.levelCount == 0 ? "Add an area to start" : "Everything here is at importance 0"
            context.draw(Text(message).font(.footnote).foregroundColor(Palette.mut), at: centre, anchor: .center)
            return
        }
        context.fill(circle(l, r: max(0, l.r0 - 2)), with: .color(Palette.bg))
        let size = min(34, l.r0 * 0.55)
        let number = Text(Format.overall(l.centre))
            .font(.system(size: size, weight: .bold).monospacedDigit())
            .foregroundColor(Palette.ink)
        if l.r0 < 60 {
            context.draw(number, at: centre, anchor: .center)
        } else {
            context.draw(number, at: CGPoint(x: l.cx, y: l.cy - 6), anchor: .center)
            context.draw(Text("weighted").font(.caption).foregroundColor(Palette.mut),
                         at: CGPoint(x: l.cx, y: l.cy + size / 2 + 4), anchor: .center)
        }
    }
}

private struct WheelDimmedKey: EnvironmentKey {
    static let defaultValue: Set<String> = []
}

extension EnvironmentValues {
    /// The bottom-level areas whose slices the wheel draws greyed out (the focus list's filter).
    var wheelDimmed: Set<String> {
        get { self[WheelDimmedKey.self] }
        set { self[WheelDimmedKey.self] = newValue }
    }
}
