import Charts
import LifeWheelCore
import SwiftUI

/// Small multiples, one per area at the current level: score (solid blue, 0–10) and
/// importance × 2 (dashed ink, so 5 reaches the top) over time.
struct TrendsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scope = model.trendsScope
        let areas = model.tree.level(scope)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if scope != nil {
                    LevelTrail(tree: model.tree, scope: scope) { model.trendsScope = $0 }
                }
                Text(scope.flatMap { model.tree.byId[$0]?.name }.map { "Score and importance over time in \($0)" }
                     ?? "Score and importance over time")
                    .font(Typo.section)
                    .foregroundStyle(Palette.ink)
                TrendLegend()
                if model.checkIns.isEmpty || areas.isEmpty {
                    Text("Trends appear after your first check-in.")
                        .font(Typo.body)
                        .foregroundStyle(Palette.mut)
                        .padding(.top, 24)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(areas) { area in
                            TrendCard(area: area) {
                                withAnimation(.easeInOut(duration: 0.2)) { model.trendsScope = area.id }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await model.reload() }
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

private struct TrendPoint: Identifiable {
    let id: String
    let date: Date
    let score: Double?
    let importance: Double
}

/// One area's score (solid) and importance × 2 (dashed, so 5 reaches the top) over every check-in.
struct TrendChart: View {
    @Environment(AppModel.self) private var model
    let area: Area
    var height: CGFloat = 100

    var body: some View {
        let tree = model.tree
        let points = model.checkIns.compactMap { c -> TrendPoint? in
            guard let d = CalendarDate.date(from: c.date) else { return nil }
            return TrendPoint(id: c.id, date: d, score: tree.score(c, area), importance: tree.importance(c, area))
        }
        let scored = points.filter { $0.score != nil }
        Chart {
            ForEach(points) { p in
                LineMark(
                    x: .value("Date", p.date),
                    y: .value("Value", p.importance * 2),
                    series: .value("Series", "Importance")
                )
                .foregroundStyle(Palette.ink)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            ForEach(scored) { p in
                LineMark(
                    x: .value("Date", p.date),
                    y: .value("Value", p.score ?? 0),
                    series: .value("Series", "Score")
                )
                .foregroundStyle(Palette.pet)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let last = scored.last {
                PointMark(x: .value("Date", last.date), y: .value("Value", last.score ?? 0))
                    .foregroundStyle(Palette.pet)
                    .symbolSize(30)
            }
        }
        .chartYScale(domain: 0...10)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 5, 10]) { _ in
                AxisGridLine().foregroundStyle(Palette.line)
            }
        }
        .chartXAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: height)
        .accessibilityLabel("\(area.name) score and importance over time")
        .accessibilityValue(summary(points))
    }

    private func summary(_ points: [TrendPoint]) -> String {
        points.map { p in
            "\(CalendarDate.string(from: p.date)): score \(Format.score(p.score)), importance \(Format.importance(p.importance))"
        }
        .joined(separator: "; ")
    }
}

/// "▬ Score (0–10)  ┄ Importance (0–5, same top)".
struct TrendLegend: View {
    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Capsule().fill(Palette.pet).frame(width: 18, height: 3)
                Text("Score (0–10)")
            }
            HStack(spacing: 6) {
                DashedLine().stroke(Palette.ink, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).frame(width: 18, height: 2)
                Text("Importance (0–5, same top)")
            }
        }
        .font(Typo.small)
        .foregroundStyle(Palette.mut)
        .accessibilityElement(children: .combine)
    }
}

private struct TrendCard: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let onDrill: () -> Void

    var body: some View {
        let tree = model.tree
        let latest = model.latest
        let hasKids = tree.hasKids(area.id)

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if hasKids {
                    Button(action: onDrill) {
                        Text("\(area.name) ›").fontWeight(.semibold).lineLimit(1)
                    }
                    .accessibilityHint("Shows its sub-areas")
                } else {
                    Text(area.name).fontWeight(.semibold).foregroundStyle(Palette.ink).lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .font(Typo.body)
            Text("\(Format.score(tree.score(latest, area))) · importance \(Format.importance(tree.importance(latest, area)))")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)

            TrendChart(area: area)
        }
        .padding(12)
        .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}

#Preview {
    TrendsView().environment(AppModel.preview(tab: .history))
}
