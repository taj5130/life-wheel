import LifeWheelCore
import SwiftUI

/// Bold run for building sentences like "Next: **Partner & love**, then Health & body."
func strong(_ s: String) -> AttributedString {
    var a = AttributedString(s)
    a.inlinePresentationIntent = .stronglyEmphasized
    return a
}

/// "Where to focus" for the current level (spec section 4): every bottom-level area, ranked; tapping
/// a row shows how it is ranked. Give it `.id(scope)` so a new level starts with no row opened.
struct FocusSection: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let previous: CheckIn?
    let scope: String?
    let onDrill: (String) -> Void

    @State private var expanded: Set<String> = []

    var body: some View {
        let rows = tree.focus(checkIn, previous, scope: scope)
        let maxPriority = max(rows.map(\.priority).max() ?? 0, 0.0001)

        VStack(alignment: .leading, spacing: 10) {
            Text(scope.flatMap { tree.byId[$0]?.name }.map { "Where to focus in \($0)" } ?? "Where to focus")
                .font(Typo.section)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(headline(rows))
                .font(Typo.body)
                .foregroundStyle(Palette.ink)

            if rows.isEmpty {
                Text("Nothing to rank yet.").font(Typo.body).foregroundStyle(Palette.mut)
            }
            ForEach(rows) { row in
                if let area = tree.byId[row.areaId] {
                    Divider().overlay(Palette.line)
                    FocusRowView(
                        tree: tree, checkIn: checkIn, area: area, row: row, maxPriority: maxPriority,
                        isExpanded: expanded.contains(row.areaId),
                        onToggle: { toggle(row.areaId) },
                        onDrill: onDrill
                    )
                }
            }
        }
    }

    private func toggle(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    private func headline(_ rows: [FocusRow]) -> AttributedString {
        let hot = rows.filter { $0.priority > 0 }
        guard checkIn != nil else { return AttributedString("Save a check-in to see your priorities.") }
        guard let first = hot.first, let firstArea = tree.byId[first.areaId] else {
            return AttributedString("Everything here is at 10. Enjoy it.")
        }
        var s = AttributedString("Next: ") + strong(firstArea.name)
        let path = tree.pathAbove(first)
        if !path.isEmpty { s += AttributedString(" (\(path.joined(separator: " › ")))") }
        if hot.count > 1, let second = tree.byId[hot[1].areaId] {
            s += AttributedString(", then \(second.name)")
        }
        s += AttributedString(".")
        return s
    }
}

/// One ranked row: the path above it (drills in to its wedge), the name, "score ±change ·
/// importance N", a bar. Tapping the row shows how it is ranked.
struct FocusRowView: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let area: Area
    let row: FocusRow
    let maxPriority: Double
    let isExpanded: Bool
    let onToggle: () -> Void
    let onDrill: (String) -> Void

    var body: some View {
        let path = tree.pathAbove(row)
        let nameColor = Palette.ink
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    if !path.isEmpty {
                        Button {
                            onDrill(row.branchId)
                        } label: {
                            Text("\(path.joined(separator: " › ")) ›")
                                .font(Typo.small)
                                .foregroundStyle(Palette.mut)
                                .multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("In \(path.joined(separator: ", "))")
                        .accessibilityHint("Opens \(path[0])")
                    }
                    Text(area.name)
                        .fontWeight(.semibold)
                        .foregroundStyle(nameColor)
                        .multilineTextAlignment(.leading)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 8)
                Button(action: onToggle) {
                    HStack(spacing: 6) {
                        summary
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(Palette.mut)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .frame(minHeight: Metrics.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(rowDescription)
                .accessibilityValue(isExpanded ? "expanded" : "collapsed")
                .accessibilityHint("Shows how it is ranked")
            }
            .font(Typo.body)

            bar
                .accessibilityHidden(true)

            if area.kind == .fading {
                FadingLine(area: area)
            }

            if isExpanded {
                Text(formula)
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            } else if row.importance == 0 {
                Text("Importance 0: not counted right now")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
        .opacity(row.importance == 0 ? 0.5 : 1)
        .accessibilityElement(children: .contain)
    }

    private var rowDescription: String {
        var s = "\(area.name): score \(Format.score(row.score))"
        if let change = Format.change(row.scoreChange) { s += " (\(change))" }
        s += ", importance \(Format.importance(row.importance))"
        let arrow = Format.importanceArrow(row.importanceChange)
        if arrow.contains("↑") { s += ", up" } else if arrow.contains("↓") { s += ", down" }
        if row.hot { s += ", needs focus" } else if row.warm { s += ", worth working on" }
        return s
    }

    private var formula: String {
        if row.importance == 0 { return "Importance 0: not counted right now" }
        return "Importance \(Format.importance(row.importance)) × (10 − \(Format.score(row.score))) = \(Format.score(row.priority))"
    }

    private var summary: some View {
        HStack(spacing: 4) {
            Text(Format.score(row.score)).fontWeight(.semibold).foregroundStyle(Palette.ink)
            if let change = Format.change(row.scoreChange) {
                Text(change).foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
            }
            Text("· importance \(Format.importance(row.importance))\(Format.importanceArrow(row.importanceChange))")
                .foregroundStyle(Palette.mut)
        }
        .font(Typo.small)
    }

    private var bar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule()
                    .fill(WheelPainter.focusColor(priority: row.priority, hot: row.hot, warm: row.warm))
                    .frame(width: max(0, geo.size.width * CGFloat(row.priority / maxPriority)))
            }
        }
        .frame(height: 6)
    }
}

/// "Worth noticing" (spec section 4), collapsed to one row "N things worth noticing" that expands
/// in place. Give it `.id(scope)` so a new level starts collapsed.
struct InsightsCard: View {
    let tree: AreaTree
    let checkIn: CheckIn?
    let previous: CheckIn?
    let scope: String?

    @State private var isOpen = false

    var body: some View {
        let insights = tree.insights(checkIn, previous, scope: scope)
        if !insights.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { isOpen.toggle() }
                } label: {
                    HStack {
                        Text("\(insights.count) \(insights.count == 1 ? "thing" : "things") worth noticing")
                            .font(Typo.body.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(Palette.mut)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .frame(minHeight: Metrics.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isOpen ? "expanded" : "collapsed")

                if isOpen {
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
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .padding(.bottom, isOpen ? 12 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        }
    }

    private func sentence(_ insight: Insight) -> AttributedString {
        let name = tree.byId[insight.areaId]?.name ?? ""
        switch insight {
        case let .lowImportanceHighScore(_, score, importance):
            return strong(name) + AttributedString(" scores \(Format.score(score)) at importance \(Format.importance(importance)). Is it taking time from something that matters more?")
        case let .importanceRoseScoreDidNot(_, fromImportance, toImportance, fromScore, toScore):
            return strong(name) + AttributedString(" rose in importance (\(Format.importance(fromImportance)) → \(Format.importance(toImportance))) but its score hasn't followed (\(Format.score(fromScore)) → \(Format.score(toScore))).")
        }
    }
}
