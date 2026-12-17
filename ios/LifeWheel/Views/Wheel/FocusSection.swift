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

    @Environment(AppModel.self) private var model
    @State private var expanded: Set<String> = []
    @AppStorage("focusFilter") private var filter: FocusFilter = .all
    @AppStorage("focusFilterWheel") private var wheelRest: FocusFilterWheel = .dimmed

    var body: some View {
        let allRows = tree.focus(checkIn, previous, scope: scope)
        let tasks = model.taskRows(checkIn, scope: scope)
        let waiting = model.waitingTaskRows(checkIn, scope: scope)
        // Repeating things to do are the fading areas; practice areas stay with the areas.
        let hasTaskish = !tasks.isEmpty || allRows.contains { tree.byId[$0.areaId]?.kind == .fading }
        let shown = hasTaskish ? filter : .all
        let rows = allRows.filter { r in tree.byId[r.areaId].map(shown.includes) ?? true }
        let items: [FocusItem] = (rows.map(FocusItem.area) + (shown == .areas ? [] : tasks.map(FocusItem.task)))
            .enumerated()
            .sorted { l, r in
                // Stable: areas keep the focus order among equals, tasks follow.
                l.element.priority != r.element.priority ? l.element.priority > r.element.priority : l.offset < r.offset
            }
            .map(\.element)
        let maxPriority = max(items.map(\.priority).max() ?? 0, 0.0001)

        VStack(alignment: .leading, spacing: 10) {
            Text(scope.flatMap { tree.byId[$0]?.name }.map { "Where to focus in \($0)" } ?? "Where to focus")
                .font(Typo.section)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            if let headline = headline(items, shown: shown) {
                Text(headline)
                    .font(Typo.body)
                    .foregroundStyle(Palette.ink)
            }

            if hasTaskish {
                Picker("Show", selection: $filter) {
                    ForEach(FocusFilter.allCases) { f in Text(f.title).tag(f) }
                }
                .pickerStyle(.segmented)
                // The wheel follows the filter; only worth asking when some slices are left out.
                if shown != .all, rows.count < allRows.count, !rows.isEmpty {
                    HStack {
                        Text("Other slices on the wheel")
                            .font(Typo.small)
                            .foregroundStyle(Palette.mut)
                        Spacer()
                        Picker("Other slices on the wheel", selection: $wheelRest.animation(.easeInOut(duration: 0.25))) {
                            ForEach(FocusFilterWheel.allCases) { w in Text(w.title).tag(w) }
                        }
                        .pickerStyle(.menu)
                        .tint(Palette.pet)
                    }
                }
            }

            if items.isEmpty {
                Text(shown != .tasks ? "Nothing to rank yet."
                     : waiting.isEmpty ? "No tasks here. Add one with + at the top."
                     : "No short-term tasks here.")
                    .font(Typo.body).foregroundStyle(Palette.mut)
            }
            ForEach(items) { item in
                switch item {
                case let .area(row):
                    if let area = tree.byId[row.areaId] {
                        Divider().overlay(Palette.line)
                        FocusRowView(
                            tree: tree, checkIn: checkIn, area: area, row: row, maxPriority: maxPriority,
                            isExpanded: expanded.contains(row.areaId),
                            onToggle: { toggle(row.areaId) },
                            onDrill: onDrill
                        )
                    }
                case let .task(row):
                    if let area = tree.byId[row.areaId] {
                        Divider().overlay(Palette.line)
                        TaskRowView(
                            tree: tree, area: area, row: row, maxPriority: maxPriority,
                            isExpanded: expanded.contains(row.id),
                            onToggle: { toggle(row.id) },
                            onComplete: {
                                Task {
                                    // A task that has been broken down is ticked a step at a time.
                                    if let step = row.task.nextStep {
                                        await model.setStep(step, done: true, of: row.task, in: area, announce: true)
                                    } else {
                                        await model.completeTask(row.task, in: area)
                                    }
                                }
                            },
                            onDrill: onDrill
                        )
                    }
                }
            }
            if shown != .areas, !waiting.isEmpty {
                Divider().overlay(Palette.line)
                WaitingTasks(tree: tree, rows: waiting)
            }
        }
    }

    private func toggle(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    /// What to do first, from the list as it is shown: "Next: **Sleep** (Health & body), then
    /// Money." A task is named like an area, by what there is to do for it. Nil when the list is
    /// of tasks only and there are none (the line under the filter says so).
    private func headline(_ items: [FocusItem], shown: FocusFilter) -> AttributedString? {
        guard checkIn != nil else { return AttributedString("Save a check-in to see your priorities.") }
        let hot = items.filter { $0.priority > 0 }
        guard let first = hot.first else {
            if shown == .tasks {
                return items.isEmpty ? nil : AttributedString("Nothing here is pressing right now.")
            }
            return AttributedString("Everything here is at 10. Enjoy it.")
        }
        var s = AttributedString("Next: ") + strong(name(first))
        let path = place(first)
        if !path.isEmpty { s += AttributedString(" (\(path.joined(separator: " › ")))") }
        if hot.count > 1 {
            s += AttributedString(", then \(name(hot[1]))")
        }
        s += AttributedString(".")
        return s
    }

    /// An area's name; for a task, what there is to do for it now.
    private func name(_ item: FocusItem) -> String {
        switch item {
        case let .area(row): tree.byId[row.areaId]?.name ?? ""
        case let .task(row): row.task.nextTitle
        }
    }

    /// Where an item is: the areas above an area, and the area (with those above it) a task is under.
    private func place(_ item: FocusItem) -> [String] {
        switch item {
        case let .area(row): tree.pathAbove(row)
        case let .task(row): tree.path(to: row.areaId).map(\.name)
        }
    }
}

/// Which rows the focus list shows. Tasks are one-off tasks plus fading areas (the repeating ones).
enum FocusFilter: String, CaseIterable, Identifiable {
    case all, areas, tasks
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .areas: "Areas"
        case .tasks: "Tasks"
        }
    }

    /// Whether a bottom-level area is one of these.
    func includes(_ area: Area) -> Bool {
        switch self {
        case .all: true
        case .areas: area.kind != .fading
        case .tasks: area.kind == .fading
        }
    }
}

/// What the wheel does with the slices the focus list's filter leaves out.
enum FocusFilterWheel: String, CaseIterable, Identifiable {
    /// Greyed out where they are; the wheel keeps its shape and its scores.
    case dimmed
    /// Gone: the rest spread out, and the scores come from what is left.
    case hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dimmed: "Dimmed"
        case .hidden: "Hidden"
        }
    }
}

/// An area row or a task row, ranked together.
enum FocusItem: Identifiable {
    case area(FocusRow)
    case task(TaskRow)

    var id: String {
        switch self {
        case let .area(r): "area-" + r.id
        case let .task(r): "task-" + r.id
        }
    }

    var priority: Double {
        switch self {
        case let .area(r): r.priority
        case let .task(r): r.priority
        }
    }
}

/// The medium- and long-term tasks that are not ranked yet, folded away under the focus list:
/// what there is to come back to, in one place. Each opens its area's page, and its term can be
/// changed here.
private struct WaitingTasks: View {
    @Environment(AppModel.self) private var model
    let tree: AreaTree
    let rows: [TaskRow]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("For later").fontWeight(.semibold).foregroundStyle(Palette.ink)
                        Text(summary).font(Typo.small).foregroundStyle(Palette.mut)
                    }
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
            .accessibilityLabel("For later: \(summary)")
            .accessibilityValue(isOpen ? "expanded" : "collapsed")

            if isOpen {
                ForEach(TaskTerm.allCases.filter { $0 != .short }) { term in
                    let group = rows.filter { $0.task.term == term }
                    if !group.isEmpty {
                        Text(term.title)
                            .font(Typo.small.weight(.semibold))
                            .foregroundStyle(Palette.mut)
                            .padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group) { row in
                            if let area = tree.byId[row.areaId] {
                                WaitingTaskRow(tree: tree, area: area, row: row)
                            }
                        }
                    }
                }
                Text("These join the list above when you make them short term, or two weeks before a due date.")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                    .padding(.top, 2)
            }
        }
        .font(Typo.body)
    }

    /// "2 medium term · 1 long term"
    private var summary: String {
        TaskTerm.allCases.compactMap { term in
            let n = rows.filter { $0.task.term == term }.count
            return n == 0 ? nil : "\(n) \(term.title.lowercased())"
        }
        .joined(separator: " · ")
    }
}

/// One waiting task: where it is and what it is (opens the area's page), and its term.
private struct WaitingTaskRow: View {
    @Environment(AppModel.self) private var model
    let tree: AreaTree
    let area: Area
    let row: TaskRow

    var body: some View {
        let path = tree.path(to: row.areaId).map(\.name).joined(separator: " › ")
        HStack(spacing: 8) {
            Button {
                model.areaPageId = area.id
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(([path] + [row.task.dueLabel.map { "Due \($0)" }, row.task.progress.map { "\($0) done" }].compactMap { $0 }).joined(separator: " · "))
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                    Text(row.task.title)
                        .foregroundStyle(Palette.ink)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens \(area.name)")

            TermMenu(term: row.task.term) { term in
                Task { await model.changeTask(row.task.id, in: area) { $0.term = term } }
            } onDelete: {
                Task { await model.deleteTask(row.task, in: area) }
            }
        }
    }
}

/// A one-off task in the focus list: a tick, the area path (drills in), the title, when it is due
/// and a bar. Tapping it shows how it is ranked. A task that has been broken down shows as its next
/// step, over the task's name and how far along it is; with every step done it is the task again,
/// left to tick off.
struct TaskRowView: View {
    let tree: AreaTree
    let area: Area
    let row: TaskRow
    let maxPriority: Double
    let isExpanded: Bool
    let onToggle: () -> Void
    let onComplete: () -> Void
    let onDrill: (String) -> Void

    var body: some View {
        let path = tree.path(to: row.areaId).map(\.name)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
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
                    Text(row.task.nextTitle)
                        .fontWeight(.semibold)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                    if let project {
                        Text(project)
                            .font(Typo.small)
                            .foregroundStyle(Palette.mut)
                            .multilineTextAlignment(.leading)
                    }
                }
                // All the width the importance leaves: next to a spacer, the text would be offered
                // only part of it and wrap early.
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onToggle) {
                    HStack(spacing: 6) {
                        // As on an area's row, less the score a task doesn't have.
                        Text("importance \(Format.importance(row.importance))")
                            .font(Typo.small)
                            .foregroundStyle(Palette.mut)
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(Palette.mut)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .frame(minHeight: Metrics.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(row.task.nextTitle), importance \(Format.importance(row.importance))"
                                    + (row.task.importance == nil ? ", \(area.name)'s" : "") + ", " + dueLabel)
                .accessibilityHint("Shows how it is ranked")
            }
            .font(Typo.body)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line)
                    Capsule()
                        .fill(WheelPainter.focusColor(priority: row.priority, hot: false, warm: (row.urgency ?? 0) >= 10))
                        .frame(width: max(0, geo.size.width * CGFloat(row.priority / maxPriority)))
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)

            // Under the bar, as on a repeating area's row: when it is due, and Did it.
            HStack(spacing: 8) {
                if let due = dueDate {
                    HStack(spacing: 4) {
                        Image(systemName: "hourglass")
                        Text(dueText(due))
                    }
                    .font(Typo.small.weight(.medium))
                    .foregroundStyle((row.urgency ?? 0) >= 10 ? Palette.acc : Palette.mut)
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 4)
                Button(action: onComplete) {
                    Label("Did it", systemImage: "checkmark")
                        .font(Typo.small.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(Palette.pet)
                .accessibilityLabel("Did \(row.task.nextTitle)")
            }
            .frame(minHeight: 32)

            if isExpanded {
                Text(formula).font(Typo.small).foregroundStyle(Palette.mut)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
        .opacity(row.importance == 0 ? 0.5 : 1)
        .accessibilityElement(children: .contain)
    }

    /// Under a step, where it comes in the task it belongs to: "Step 2 of 3 in Buy a house". With
    /// every step done, "All 3 steps done". Nil for a plain task.
    private var project: String? {
        row.task.nextStepPlace.map { "\($0) in \(row.task.title)" } ?? row.task.allStepsDone
    }

    /// The midnight that ends its due day: a task is due by the end of the day, as a repeating
    /// area with no time set is. Nil with no due date.
    private var dueDate: Date? {
        guard let due = row.task.due, let day = CalendarDate.date(from: due) else { return nil }
        let start = Calendar.current.startOfDay(for: day)
        return Calendar.current.date(byAdding: .day, value: 1, to: start)
    }

    private var dueLabel: String { dueDate.map { dueText($0) } ?? "No due date" }

    private var formula: String {
        let own = row.task.importance != nil
        if row.importance == 0 {
            return own ? "Its importance is 0: not counted right now" : "\(area.name) has importance 0: not counted right now"
        }
        let whose = own ? "its own importance" : "\(area.name)'s importance"
        if row.task.term != .short, let u = row.urgency {
            return "\(row.task.term.title), so only its due date counts: \(whose) \(Format.importance(row.importance)) × due soon \(Format.score(u)) = \(Format.score(row.priority))"
        }
        if let u = row.urgency, u > row.gap {
            return "\(own ? "Its own importance" : "\(area.name)'s importance") \(Format.importance(row.importance)) × due soon \(Format.score(u)) = \(Format.score(row.priority))"
        }
        if own {
            return "Its own importance \(Format.importance(row.importance)) × (10 − \(area.name)'s \(Format.score(10 - row.gap))) = \(Format.score(row.priority))"
                + (row.task.due == nil ? "" : ". It climbs as the due date gets close.")
        }
        return "Ranked with \(area.name): importance \(Format.importance(row.importance)) × (10 − \(Format.score(10 - row.gap))) = \(Format.score(row.priority))"
            + (row.task.due == nil ? "" : ". It climbs as the due date gets close.")
    }
}

/// One ranked row: the path above it (drills in to its wedge), the name, "score ±change ·
/// importance N", a bar. Tapping the row shows how it is ranked.
struct FocusRowView: View {
    @Environment(AppModel.self) private var model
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
                    Button {
                        model.areaPageId = area.id
                    } label: {
                        // The chevron stays with the last word when the name wraps.
                        (Text(area.name).fontWeight(.semibold).foregroundColor(nameColor)
                            + Text(" ")
                            + Text(Image(systemName: "chevron.right")).font(.caption2.weight(.semibold)).foregroundColor(Palette.mut))
                            .multilineTextAlignment(.leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(area.name)")
                    .accessibilityHint("What a 10 looks like, next steps and how it has moved")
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

            if area.kind == .practice {
                PracticeLine(skill: tree.inherited(checkIn, area), keep: tree.keepingUp(checkIn, area))
            }
            if area.kind.isRepeating {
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
        let gap = max(0, 10 - (row.score ?? 10))
        if let u = row.urgency, u > gap {
            return "Importance \(Format.importance(row.importance)) × due soon \(Format.score(u)) = \(Format.score(row.priority)). It climbs faster the closer it gets to due, and is at its highest on the day."
        }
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
