import AppIntents
import LifeWheelCore
import SwiftUI
import WidgetKit

// The Life Wheel widget: the wheel of the latest check-in and the areas to focus on, worked out
// with LifeWheelCore from what the app last left in the App Group (`WidgetSnapshot`).

struct WheelEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct WheelProvider: TimelineProvider {
    func placeholder(in context: Context) -> WheelEntry {
        WheelEntry(date: Date(), snapshot: WidgetSamples.snapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (WheelEntry) -> Void) {
        PaletteStore.shared.reload()
        // The widget gallery shows sample data until the app has saved something.
        let real = WidgetSnapshot.read()
        let useSample = context.isPreview && (real?.latest == nil)
        completion(WheelEntry(date: Date(), snapshot: useSample ? WidgetSamples.snapshot : real))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WheelEntry>) -> Void) {
        PaletteStore.shared.reload()
        // The app asks for a redraw whenever its data changes; past midnight "N days ago" moves on.
        let now = Date()
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1),
                                                 matchingPolicy: .nextTime) ?? now.addingTimeInterval(86_400)
        completion(Timeline(entries: [WheelEntry(date: now, snapshot: WidgetSnapshot.read())], policy: .after(midnight)))
    }
}

/// Everything the views need, worked out once per entry.
struct WheelFacts {
    let tree: AreaTree
    let latest: CheckIn
    let previous: CheckIn?
    let overall: Double?
    let change: String?
    let focus: [FocusRow]
    let daysSince: Int?

    init?(_ s: WidgetSnapshot?) {
        guard let s, let latest = s.latest else { return nil }
        let tree = AreaTree(s.areas)
        guard !tree.areas.isEmpty else { return nil }
        self.tree = tree
        self.latest = latest
        previous = s.previous
        overall = tree.overall(latest)
        let po = tree.overall(s.previous)
        change = (overall != nil && po != nil) ? Format.change(overall! - po!, oneDecimal: true) : nil
        focus = tree.focus(latest, s.previous)
        daysSince = CalendarDate.daysBetween(latest.date, CalendarDate.today())
    }

    /// Areas that need something (priority above 0), for the "Next:" lines.
    var needing: [FocusRow] { focus.filter { $0.priority > 0 } }

    var daysText: String {
        guard let d = daysSince else { return "" }
        switch d {
        case ..<1: return "Checked in today"
        case 1: return "Checked in yesterday"
        default: return "\(d) days since check-in"
        }
    }
}

// MARK: - Views

struct LifeWheelWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WheelEntry

    var body: some View {
        Group {
            if let facts = WheelFacts(entry.snapshot) {
                switch family {
                case .systemSmall: SmallView(facts: facts)
                case .systemLarge: LargeView(facts: facts)
                case .accessoryRectangular: RectangularView(facts: facts)
                case .accessoryCircular: CircularView(facts: facts)
                default: MediumView(facts: facts)
                }
            } else {
                EmptyStateView(hasAreas: !(entry.snapshot?.areas.isEmpty ?? true))
            }
        }
        .containerBackground(for: .widget) { Palette.bg }
    }
}

/// The wheel without labels, scaled to fit, with the weighted score in the hole.
struct WheelGlyph: View {
    let facts: WheelFacts

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            // Laid out at a fixed size, then scaled: WheelLayout leaves room for labels we don't draw.
            let l = WheelLayout(tree: facts.tree, checkIn: facts.latest, previous: facts.previous, scope: nil,
                                width: 400, height: 400)
            let scale = CGFloat((Double(side) / 2 - 1) / l.R)
            ZStack {
                Canvas { ctx, size in
                    ctx.translateBy(x: size.width / 2, y: size.height / 2)
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.translateBy(x: -l.cx, y: -l.cy)
                    WheelPainter.drawBase(ctx, l)
                    WheelPainter.drawWedges(ctx, l)
                    for w in l.wedges {
                        if let p = w.previousScore {
                            ctx.stroke(WheelPainter.arc(l, r: l.radius(p), a0: w.start, a1: w.end),
                                       with: .color(Palette.ink.opacity(0.35)), lineWidth: 1.2 / scale)
                        }
                    }
                }
                Circle()
                    .fill(Palette.bg)
                    .frame(width: 2 * l.r0 * scale - 3, height: 2 * l.r0 * scale - 3)
                Text(Format.overall(l.centre))
                    .font(.system(size: max(11, l.r0 * scale * 0.62), weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(Palette.ink)
                    .frame(width: 2 * l.r0 * scale - 4)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Life wheel, weighted score \(Format.overall(facts.overall))")
    }
}

struct SmallView: View {
    let facts: WheelFacts

    var body: some View {
        VStack(spacing: 6) {
            WheelGlyph(facts: facts)
            if let first = facts.needing.first, let name = facts.tree.byId[first.areaId]?.name {
                (Text("Next: ").foregroundStyle(Palette.mut) + Text(name).foregroundStyle(Palette.acc).bold())
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

struct MediumView: View {
    let facts: WheelFacts

    var body: some View {
        HStack(spacing: 14) {
            WheelGlyph(facts: facts)
                .frame(width: 112)
            FocusPage(facts: facts, family: "medium", pageSize: 5, compact: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct LargeView: View {
    let facts: WheelFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                WheelGlyph(facts: facts)
                    .frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Format.overall(facts.overall))
                            .font(.title.weight(.bold).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                        if let change = facts.change {
                            Text(change)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
                        }
                    }
                    Text("weighted score")
                        .font(.caption)
                        .foregroundStyle(Palette.mut)
                    Text(facts.daysText)
                        .font(.caption)
                        .foregroundStyle(Palette.mut)
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            FocusPage(facts: facts, family: "large", pageSize: 7, compact: false)
        }
    }
}

/// "Where to focus", every area, one page at a time. Widgets can't scroll, so the arrows in the
/// header move the page (`FocusPageIntent`); where each widget size is up to is kept in the App Group.
struct FocusPage: View {
    let facts: WheelFacts
    let family: String
    let pageSize: Int
    /// Medium: names only, no bars, and no "1–5 of 13" (there is no room for it beside the title).
    let compact: Bool

    var body: some View {
        let rows = facts.focus
        let start = FocusPageStore.start(family, count: rows.count, pageSize: pageSize)
        let shown = Array(rows.dropFirst(start).prefix(pageSize))
        let maxPriority = max(rows.map(\.priority).max() ?? 0, 0.0001)
        let pages = rows.count > pageSize
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("Where to focus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.mut)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if pages && !compact {
                    Text("\(start + 1)–\(start + shown.count) of \(rows.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Palette.mut)
                        .lineLimit(1)
                }
                if pages {
                    PageArrow(family: family, step: -pageSize, pageSize: pageSize, enabled: start > 0)
                    PageArrow(family: family, step: pageSize, pageSize: pageSize,
                              enabled: start + pageSize < rows.count)
                }
            }
            if facts.needing.isEmpty {
                Text("Everything is at 10. Enjoy it.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ink)
            }
            ForEach(shown) { row in
                CompactFocusLine(facts: facts, row: row, showPath: !compact, showBar: !compact, maxPriority: maxPriority)
            }
            Spacer(minLength: 0)
        }
    }
}

struct PageArrow: View {
    let family: String
    let step: Int
    let pageSize: Int
    let enabled: Bool

    var body: some View {
        Button(intent: FocusPageIntent(family: family, step: step, pageSize: pageSize)) {
            Image(systemName: step < 0 ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.bold))
                .foregroundStyle(enabled ? Palette.pet : Palette.mut.opacity(0.4))
                .frame(width: 24, height: 22)
                .background(Palette.line.opacity(enabled ? 1 : 0.5), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(step < 0 ? "Previous areas" : "More areas")
    }
}

/// One line per area: "Health & body › **Sleep**" and its score, with a thin priority bar on the
/// large widget. Coral names are the ones to focus on now; importance 0 is faded, as in the app.
struct CompactFocusLine: View {
    let facts: WheelFacts
    let row: FocusRow
    let showPath: Bool
    let showBar: Bool
    let maxPriority: Double

    var body: some View {
        let name = facts.tree.byId[row.areaId]?.name ?? ""
        let path = facts.tree.pathAbove(row)
        let shownPath = showPath ? path : []
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                (Text(shownPath.isEmpty ? "" : shownPath.joined(separator: " › ") + " › ").foregroundStyle(Palette.mut)
                    .font(.caption2)
                 + Text(name).foregroundStyle(row.hot ? Palette.acc : Palette.ink).font(.footnote.weight(.semibold)))
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer(minLength: 4)
                Text(Format.score(row.score))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Palette.ink)
            }
            if showBar {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.line)
                        Capsule()
                            .fill(row.hot ? Palette.acc : row.warm ? Palette.accSoft : Palette.fine)
                            .frame(width: geo.size.width * CGFloat(row.priority / maxPriority))
                    }
                }
                .frame(height: 3)
            }
        }
        .opacity(row.importance == 0 ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([name] + (path.isEmpty ? [] : ["in " + path.joined(separator: ", ")])
                             + ["score \(Format.score(row.score))"]).joined(separator: ", "))
    }
}

/// Where each widget size's list starts, in the App Group's defaults.
enum FocusPageStore {
    private static var defaults: UserDefaults? { WidgetSnapshot.appGroup.flatMap { UserDefaults(suiteName: $0) } }
    private static func key(_ family: String) -> String { "widget.focusStart.\(family)" }

    static func clamp(_ start: Int, count: Int, pageSize: Int) -> Int {
        min(max(0, start), max(0, count - 1) / max(pageSize, 1) * max(pageSize, 1))
    }

    static func start(_ family: String, count: Int, pageSize: Int) -> Int {
        clamp(defaults?.integer(forKey: key(family)) ?? 0, count: count, pageSize: pageSize)
    }

    static func move(_ family: String, by step: Int, pageSize: Int) {
        let count = WheelFacts(WidgetSnapshot.read())?.focus.count ?? 0
        let now = start(family, count: count, pageSize: pageSize)
        defaults?.set(clamp(now + step, count: count, pageSize: pageSize), forKey: key(family))
    }
}

/// The widget's up/down arrows.
struct FocusPageIntent: AppIntent {
    static var title: LocalizedStringResource = "Page through where to focus"
    static var isDiscoverable = false

    @Parameter(title: "Widget size") var family: String
    @Parameter(title: "Step") var step: Int
    @Parameter(title: "Page size") var pageSize: Int

    init() {}

    init(family: String, step: Int, pageSize: Int) {
        self.family = family
        self.step = step
        self.pageSize = pageSize
    }

    func perform() async throws -> some IntentResult {
        FocusPageStore.move(family, by: step, pageSize: pageSize)
        return .result()
    }
}

/// Lock Screen: the next area to focus on.
struct RectangularView: View {
    let facts: WheelFacts

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Life Wheel \(Format.overall(facts.overall))")
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            ForEach(facts.needing.prefix(2)) { row in
                Text(facts.tree.byId[row.areaId]?.name ?? "")
                    .font(.caption)
                    .lineLimit(1)
            }
            if facts.needing.isEmpty { Text("Nothing to focus on").font(.caption) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Lock Screen: the weighted score as a ring.
struct CircularView: View {
    let facts: WheelFacts

    var body: some View {
        Gauge(value: min(10, max(0, facts.overall ?? 0)), in: 0...10) {
            Text("Life")
        } currentValueLabel: {
            Text(Format.overall(facts.overall))
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

struct EmptyStateView: View {
    @Environment(\.widgetFamily) private var family
    let hasAreas: Bool

    var body: some View {
        let message = hasAreas ? "Save a check-in to see your wheel." : "Open Life Wheel to get started."
        if family == .accessoryRectangular || family == .accessoryCircular {
            Text(hasAreas ? "Check in" : "Life Wheel").font(.caption)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "chart.pie")
                    .font(.title2)
                    .foregroundStyle(Palette.pet)
                Text("Life Wheel")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Palette.mut)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - Widget

struct LifeWheelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LifeWheel", provider: WheelProvider()) { entry in
            LifeWheelWidgetView(entry: entry)
        }
        .configurationDisplayName("Life Wheel")
        .description("Your wheel and where to focus next.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct LifeWheelWidgets: WidgetBundle {
    var body: some Widget {
        LifeWheelWidget()
    }
}

// MARK: - Sample data for the widget gallery

enum WidgetSamples {
    static let snapshot: WidgetSnapshot = {
        func area(_ id: String, _ parent: String?, _ name: String, _ order: Int, _ w: Int) -> Area {
            Area(id: id, parentId: parent, name: name, sortOrder: order, defaultImportance: w)
        }
        let areas = [
            area("h", nil, "Health & body", 0, 5), area("hs", "h", "Sleep", 0, 5), area("hm", "h", "Movement", 1, 4),
            area("w", nil, "Work & career", 1, 4), area("m", nil, "Money", 2, 3),
            area("p", nil, "Partner & love", 3, 5), area("f", nil, "Family & friends", 4, 4),
            area("g", nil, "Growth & learning", 5, 3), area("j", nil, "Fun & play", 6, 3),
        ]
        func item(_ s: Double?, _ w: Int) -> CheckInItem { CheckInItem(score: s, importance: w) }
        let scores: [String: Double] = ["hs": 5, "hm": 7, "w": 7, "m": 6, "p": 5, "f": 7, "g": 7, "j": 9]
        var items: [String: CheckInItem] = [:]
        for a in areas { items[a.id] = item(scores[a.id], a.defaultImportance) }
        let latest = CheckIn(id: "s2", date: CalendarDate.today(), createdAt: "2026-01-01T00:00:00Z", items: items)
        var before = items
        before["p"] = item(4, 5)
        before["hs"] = item(6, 5)
        let previous = CheckIn(id: "s1", date: CalendarDate.offset(days: -14), createdAt: "2026-01-01T00:00:00Z", items: before)
        return WidgetSnapshot(areas: areas, latest: latest, previous: previous, checkInCount: 2)
    }()
}

#Preview(as: .systemMedium) {
    LifeWheelWidget()
} timeline: {
    WheelEntry(date: Date(), snapshot: WidgetSamples.snapshot)
}
