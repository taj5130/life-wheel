import LifeWheelCore
import SwiftUI

/// Bold run for building sentences like "Next: **Partner & love**, then Health & body."
func strong(_ s: String) -> AttributedString {
    var a = AttributedString(s)
    a.inlinePresentationIntent = .stronglyEmphasized
    return a
}

/// "Where to focus" for the current level (spec section 4).
struct FocusSection: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let previous: CheckIn?
    let scope: String?
    let onDrill: (String) -> Void

    var body: some View {
        let rows = tree.focus(checkIn, previous, scope: scope)
        let maxPriority = max(rows.map(\.priority).max() ?? 0, 0.0001)

        VStack(alignment: .leading, spacing: 12) {
            Text(scope.flatMap { tree.byId[$0]?.name }.map { "Where to focus in \($0)" } ?? "Where to focus")
                .font(Typo.section)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(headline(rows))
                .font(Typo.body)
                .foregroundStyle(Palette.ink)
            Text("Ranked by importance × distance from 10. The top few are in coral; in each, the sub-area pulling it down most is in bold.")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)

            if rows.isEmpty {
                Text("Nothing to rank yet.").font(Typo.body).foregroundStyle(Palette.mut)
            }
            ForEach(rows) { row in
                if let area = tree.byId[row.areaId] {
                    Divider().overlay(Palette.line)
                    FocusRowView(tree: tree, checkIn: checkIn, area: area, row: row, maxPriority: maxPriority, onDrill: onDrill)
                }
            }
        }
    }

    private func headline(_ rows: [FocusRow]) -> AttributedString {
        let hot = rows.filter { $0.priority > 0 }
        guard checkIn != nil else { return AttributedString("Save a check-in to see your priorities.") }
        guard let first = hot.first, let firstArea = tree.byId[first.areaId] else {
            return AttributedString("Everything here is at 10. Enjoy it.")
        }
        var s = AttributedString("Next: ") + strong(firstArea.name)
        if let drag = first.drag {
            let path = tree.pathNames(from: first.areaId, to: drag.leafId).joined(separator: " › ").lowercased()
            s += AttributedString(" (mostly \(path))")
        }
        if hot.count > 1, let second = tree.byId[hot[1].areaId] {
            s += AttributedString(", then \(second.name)")
        }
        s += AttributedString(".")
        return s
    }
}

struct FocusRowView: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let area: Area
    let row: FocusRow
    let maxPriority: Double
    let onDrill: (String) -> Void

    var body: some View {
        let hasKids = tree.hasKids(area.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if hasKids {
                    Button {
                        onDrill(area.id)
                    } label: {
                        Text("\(area.name) ›").fontWeight(.semibold)
                    }
                    .accessibilityLabel(area.name)
                    .accessibilityHint("Shows its sub-areas")
                } else {
                    Text(area.name).fontWeight(.semibold).foregroundStyle(Palette.ink)
                }
                Spacer(minLength: 8)
                summary
            }
            .font(Typo.body)

            bar
                .accessibilityHidden(true)

            Text(formula)
                .font(Typo.small)
                .foregroundStyle(Palette.mut)

            if hasKids {
                childLine
            }
        }
        .padding(.vertical, 4)
        .opacity(row.importance == 0 ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }

    private var formula: String {
        if row.importance == 0 { return "Importance 0: not counted right now" }
        return "Importance \(row.importance) × (10 − \(Format.score(row.score))) = \(Format.score(row.priority))"
    }

    private var summary: some View {
        HStack(spacing: 4) {
            Text(Format.score(row.score)).fontWeight(.semibold).foregroundStyle(Palette.ink)
            if let change = Format.change(row.scoreChange) {
                Text(change).foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
            }
            Text("· importance \(row.importance)\(Format.importanceArrow(row.importanceChange))")
                .foregroundStyle(Palette.mut)
        }
        .font(Typo.small)
    }

    private var bar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule()
                    .fill(row.hot ? Palette.acc : Palette.pet)
                    .frame(width: max(0, geo.size.width * CGFloat(row.priority / maxPriority)))
            }
        }
        .frame(height: 6)
    }

    /// Child scores with the drag branch in bold, then the deepest drag when it is deeper than one level.
    @ViewBuilder
    private var childLine: some View {
        let kids = tree.liveKids(checkIn, area)
        let path = row.drag.map { tree.pathNames(from: area.id, to: $0.leafId) } ?? []
        let branch = path.first
        if !kids.isEmpty {
            Text(kidsText(kids, branch: branch))
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
        }
        if let drag = row.drag, path.count > 1 {
            Text(AttributedString("Deepest drag: ") + strong("\(path.joined(separator: " › ")) \(Format.score(drag.score))"))
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
        }
    }

    private func kidsText(_ kids: [Area], branch: String?) -> AttributedString {
        var out = AttributedString()
        for (i, k) in kids.enumerated() {
            if i > 0 { out += AttributedString(" · ") }
            let piece = "\(k.name) \(Format.score(tree.score(checkIn, k)))"
            out += k.name == branch ? strong(piece) : AttributedString(piece)
        }
        return out
    }
}

/// "Worth noticing" (spec section 4).
struct InsightsCard: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let previous: CheckIn?
    let scope: String?

    var body: some View {
        let insights = tree.insights(checkIn, previous, scope: scope)
        if !insights.isEmpty {
            Card {
                Text("Worth noticing")
                    .font(Typo.section)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(insights.enumerated()), id: \.offset) { _, insight in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        Text(sentence(insight))
                    }
                    .font(Typo.body)
                    .foregroundStyle(Palette.ink)
                }
            }
        }
    }

    private func sentence(_ insight: Insight) -> AttributedString {
        let name = tree.byId[insight.areaId]?.name ?? ""
        switch insight {
        case let .lowImportanceHighScore(_, score, importance):
            return strong(name) + AttributedString(" scores \(Format.score(score)) at importance \(importance). Is it taking time from something that matters more?")
        case let .importanceRoseScoreDidNot(_, fromImportance, toImportance, fromScore, toScore):
            return strong(name) + AttributedString(" rose in importance (\(fromImportance) → \(toImportance)) but its score hasn't followed (\(Format.score(fromScore)) → \(Format.score(toScore))).")
        }
    }
}
