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
    /// False draws the wheel alone, filling the frame (the colour preview in Data).
    var showLabels = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        // Read here so picking a colour in Data › Colours redraws the Canvas layers below.
        let picks = PaletteStore.shared.picks
        GeometryReader { geo in
            let _ = picks
            let layout = WheelLayout(
                tree: tree, checkIn: checkIn, previous: previous, scope: scope,
                width: Double(geo.size.width), height: Double(geo.size.height),
                lineHeight: showLabels ? WheelPainter.labelLineHeight() : 0,
                measure: { text, bold in showLabels ? WheelPainter.labelWidth(text, bold: bold) : 0 }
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
                    WheelPainter.drawOverlay(context, layout, labels: showLabels)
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
        var parts = ["\(w.name): score \(Format.score(w.score)), importance \(Format.importance(w.importance))"]
        if let p = w.previousScore { parts.append("previous \(Format.score(p))") }
        if w.hot { parts.append("needs focus") }
        if w.hasKids { parts.append("has sub-areas") }
        return parts.joined(separator: ", ")
    }
}

#Preview {
    let model = AppModel.preview()
    return WheelView(tree: model.tree, checkIn: model.latest, previous: model.wheelPrevious, scope: nil)
        .padding()
}
