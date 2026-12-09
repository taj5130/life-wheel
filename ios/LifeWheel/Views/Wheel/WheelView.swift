import LifeWheelCore
import SwiftUI
import UIKit

/// The wheel for one level (spec section 5), drawn with Canvas from `WheelLayout`.
/// Tapping a wedge that has sub-areas calls `onDrill`.
struct WheelView: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let previous: CheckIn?
    let scope: String?
    var onDrill: ((String) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        GeometryReader { geo in
            let layout = WheelLayout(
                tree: tree, checkIn: checkIn, previous: previous, scope: scope,
                width: Double(geo.size.width), height: Double(geo.size.height),
                lineHeight: WheelPainter.labelLineHeight(),
                measure: { text, bold in WheelPainter.labelWidth(text, bold: bold) }
            )
            ZStack {
                Canvas { context, _ in
                    WheelPainter.drawBase(context, layout)
                }
                Canvas { context, _ in
                    WheelPainter.drawWedges(context, layout)
                }
                .scaleEffect(grown ? 1 : 0.3)
                Canvas { context, _ in
                    WheelPainter.drawOverlay(context, layout)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                if let wedge = layout.hitTest(x: Double(location.x), y: Double(location.y)), wedge.hasKids {
                    onDrill?(wedge.areaId)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilitySummary(layout))
            .accessibilityChildren {
                ForEach(layout.wedges) { wedge in
                    Rectangle()
                        .accessibilityLabel(wedgeDescription(wedge))
                        .accessibilityAddTraits(wedge.hasKids ? .isButton : [])
                        .accessibilityHint(wedge.hasKids ? "Shows its sub-areas" : "")
                        .accessibilityAction {
                            if wedge.hasKids { onDrill?(wedge.areaId) }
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
    }

    private func accessibilitySummary(_ layout: WheelLayout) -> String {
        if layout.wedges.isEmpty { return "Life wheel, nothing to show yet" }
        return "Life wheel, weighted score \(Format.overall(layout.centre))"
    }

    private func wedgeDescription(_ w: WheelLayout.Wedge) -> String {
        var parts = ["\(w.name): score \(Format.score(w.score)), importance \(w.importance)"]
        if let p = w.previousScore { parts.append("previous \(Format.score(p))") }
        if w.hot { parts.append("needs focus") }
        if w.hasKids { parts.append("has sub-areas") }
        return parts.joined(separator: ", ")
    }
}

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

    /// One filled sector per leaf slice, radius by the leaf's score.
    static func drawWedges(_ context: GraphicsContext, _ l: WheelLayout) {
        for w in l.wedges {
            let fill = w.hot ? Palette.acc : Palette.pet
            for s in w.slices {
                guard let v = s.score, v > 0, s.end > s.start else { continue }
                context.fill(sector(l, ri: l.r0, ro: l.radius(v), a0: s.start, a1: s.end), with: .color(fill))
            }
        }
    }

    /// Previous check-in arcs, labels and the centre.
    static func drawOverlay(_ context: GraphicsContext, _ l: WheelLayout) {
        for w in l.wedges {
            if let p = w.previousScore {
                context.stroke(arc(l, r: l.radius(p), a0: w.start, a1: w.end),
                               with: .color(Palette.ink.opacity(0.4)), lineWidth: 1.5)
            }
        }

        for label in l.labels {
            let x: CGFloat
            switch label.anchor {
            case .start: x = 0
            case .middle: x = 0.5
            case .end: x = 1
            }
            // The name wraps onto up to two lines (WheelLayout.labelLines); each line is drawn
            // centred on its own y.
            for line in label.lines {
                var run = AttributedString(line.text)
                run.foregroundColor = Palette.ink
                if let v = line.value {
                    var value = AttributedString(line.text.isEmpty ? v : " " + v)
                    value.foregroundColor = label.hot ? Palette.acc : Palette.ink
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

#Preview {
    let model = AppModel.preview()
    return WheelView(tree: model.tree, checkIn: model.latest, previous: model.wheelPrevious, scope: nil)
        .padding()
}
