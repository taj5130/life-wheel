import LifeWheelCore
import SwiftUI

/// One area's own page, opened from the focus list, a wheel slice, the level trail or the Areas
/// tab (`AppModel.areaPageId`): where it stands, what a 10 looks like, its next steps, how it has
/// moved and what was noted. A fading or practice area also has its period, "Did it" and reminders.
struct AreaPage: View {
    @Environment(\.dismiss) private var dismiss
    let areaId: String

    var body: some View {
        NavigationStack {
            AreaPageContent(areaId: areaId)
                // A sub-area opens on top, inside the same sheet.
                .navigationDestination(for: AreaPageLink.self) { link in
                    AreaPageContent(areaId: link.areaId)
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .presentationDetents([.large])
    }
}

/// A sub-area to open from its parent's page.
private struct AreaPageLink: Hashable {
    let areaId: String
}

private struct AreaPageContent: View {
    @Environment(AppModel.self) private var model
    let areaId: String

    var body: some View {
        Group {
            if let area = model.tree.byId[areaId] {
                page(area)
            } else {
                ContentUnavailableView("This area was removed", systemImage: "questionmark.circle")
            }
        }
        .navigationTitle(model.tree.byId[areaId]?.name ?? "Area")
        .navigationBarTitleDisplayMode(.inline)
        .background(Palette.bg)
    }

    private func page(_ area: Area) -> some View {
        let tree = model.tree
        // Right now: the latest check-in, with fading areas at today's value.
        let now = tree.framed(.now, checkIns: model.checkIns, today: CalendarDate.today())
        let previous = model.latest.flatMap { model.previous(of: $0) }
        let kids = tree.kidsOf(area.id)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                AreaStanding(area: area, checkIn: now, previous: previous)

                if area.kind.isRepeating {
                    FadingStatus(area: area)
                }
                // A fading area is at 10 the moment it is done: there is nothing to describe.
                if area.kind != .fading {
                    TenEditor(area: area)
                        .id("ten-" + area.id)
                }
                NextSteps(area: area)
                if !kids.isEmpty {
                    subAreas(kids, checkIn: now)
                }
                // A fading area's history is when it was done, not what it was rated.
                if area.kind != .fading, model.checkIns.count >= 2 {
                    trend(area)
                }
                if area.kind.isRepeating {
                    FadingReminders(area: area)
                    FadingDoneLog(area: area)
                }
                notes(area)
            }
            .padding(16)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func subAreas(_ kids: [Area], checkIn: CheckIn?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sub-areas").font(Typo.section).foregroundStyle(Palette.ink)
            Card {
                ForEach(Array(kids.enumerated()), id: \.element.id) { index, kid in
                    if index > 0 { Divider() }
                    NavigationLink(value: AreaPageLink(areaId: kid.id)) {
                        HStack(spacing: 8) {
                            Text(kid.name)
                                .font(Typo.body)
                                .foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text(Format.score(model.tree.score(checkIn, kid)))
                                .font(Typo.body.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Palette.ink)
                            Image(systemName: "chevron.right")
                                .imageScale(.small)
                                .foregroundStyle(Palette.mut)
                        }
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(kid.name), score \(Format.score(model.tree.score(checkIn, kid)))")
                }
            }
        }
    }

    private func trend(_ area: Area) -> some View {
        let first = model.checkIns.first?.date, last = model.checkIns.last?.date
        return VStack(alignment: .leading, spacing: 8) {
            Text("Over time").font(Typo.section).foregroundStyle(Palette.ink)
            Card {
                TrendChart(area: area, height: 140)
                if let first, let last {
                    HStack {
                        Text(CalendarDate.display(first))
                        Spacer()
                        Text(CalendarDate.display(last))
                    }
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                    .accessibilityHidden(true)
                }
                TrendLegend()
            }
        }
    }

    /// What was written about it in check-ins, newest first.
    @ViewBuilder
    private func notes(_ area: Area) -> some View {
        let notes = model.checkIns.reversed().compactMap { c -> PastNote? in
            guard let text = c.items[area.id]?.note, !text.isEmpty else { return nil }
            return PastNote(id: c.id, date: c.date, text: text)
        }
        if !notes.isEmpty {
            PastNotes(notes: notes)
        }
    }
}

// MARK: - Where it stands

/// The score, its change since the check-in before, how it ranks and its importance.
private struct AreaStanding: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let checkIn: CheckIn?
    let previous: CheckIn?

    var body: some View {
        let tree = model.tree
        let score = tree.score(checkIn, area)
        let before = tree.score(previous, area)
        let change = (score != nil && before != nil) ? Format.change(score! - before!) : nil
        let importance = tree.importance(checkIn, area)
        let row = tree.focus(checkIn, previous, scope: nil).first { $0.areaId == area.id }
        let above = tree.path(to: area.id).dropLast().map(\.name)

        VStack(alignment: .leading, spacing: 6) {
            if !above.isEmpty {
                Text(above.joined(separator: " › "))
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // A fading area's value is in the tiles just below.
                if area.kind != .fading {
                    Text(Format.score(score))
                        .font(Typo.bigNumber)
                        .foregroundStyle(Palette.ink)
                    if let change {
                        Text(change)
                            .font(Typo.body.weight(.semibold))
                            .foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
                    }
                    Spacer(minLength: 8)
                }
                if let row, row.hot || row.warm {
                    rank(row)
                }
            }
            Text(importanceLine(importance, hasKids: tree.hasKids(area.id)))
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "● Focus now": the same colour as its bar in Where to focus.
    private func rank(_ row: FocusRow) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(WheelPainter.focusColor(priority: row.priority, hot: row.hot, warm: row.warm))
                .frame(width: 9, height: 9)
            Text(row.hot ? "Focus now" : "Worth working on too")
                .font(Typo.small.weight(.medium))
                .foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Palette.pane, in: Capsule())
    }

    private func importanceLine(_ importance: Double, hasKids: Bool) -> String {
        if importance == 0 { return "Importance 0: not counted right now" }
        let text = "Importance \(Format.importance(importance))"
        if hasKids { return text + ", worked out from its sub-areas" }
        if area.kind == .practice { return text + " · the score is the skill you rate in check-ins" }
        return text
    }
}

// MARK: - What a 10 looks like

/// The person's own description of the area at its best. Saved a moment after typing stops, when
/// the field loses focus and when the page closes.
private struct TenEditor: View {
    @Environment(AppModel.self) private var model
    let area: Area
    @State private var text: String
    @FocusState private var focused: Bool

    init(area: Area) {
        self.area = area
        _text = State(initialValue: area.ten)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What a 10 looks like").font(Typo.section).foregroundStyle(Palette.ink)
            TextField("What's true when this is as good as it gets? What are you doing, and how does it feel?",
                      text: $text, axis: .vertical)
                .lineLimit(3...14)
                .font(Typo.body)
                .foregroundStyle(Palette.ink)
                .padding(12)
                .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
                .focused($focused)
                .accessibilityLabel("What a 10 looks like for \(area.name)")
            if text.count > Area.tenLimit {
                Text("Only the first \(Area.tenLimit) characters are kept.")
                    .font(Typo.small)
                    .foregroundStyle(Palette.acc)
            }
        }
        .onChange(of: area.ten) { _, saved in
            // Changed somewhere else (an import, another device): take it, unless it is being typed.
            if !focused { text = saved }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { save() }
        }
        .onDisappear(perform: save)
        .task(id: text) {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { save() }
        }
    }

    private func save() {
        let current = model.tree.byId[area.id] ?? area
        guard Area.cleanTen(text) != current.ten else { return }
        Task { await model.setTen(current, text) }
    }
}

// MARK: - Next steps

/// The area's one-off tasks, as its next steps: tick one off, rename it, give it a due date or a
/// term, add one. The short-term ones come first, with the line that adds one; the medium- and
/// long-term ones have a group each once there are any, and the ones ticked off are folded away
/// under them.
private struct NextSteps: View {
    @Environment(AppModel.self) private var model
    let area: Area
    @State private var newTitle = ""
    /// The term the next added step gets. It stays as picked while the page is open, for adding
    /// several of a kind.
    @State private var newTerm: TaskTerm = .short
    @FocusState private var adding: Bool

    private var canAdd: Bool { !newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let later = TaskTerm.allCases.filter { $0 != .short }
            .map { term in (term: term, tasks: area.tasks.filter { $0.term == term }) }
            .filter { !$0.tasks.isEmpty }
        VStack(alignment: .leading, spacing: 8) {
            Text("Next steps").font(Typo.section).foregroundStyle(Palette.ink)
            if !later.isEmpty { groupTitle(TaskTerm.short.title) }
            Card {
                ForEach(area.tasks.filter { $0.term == .short }) { task in
                    TaskEditLine(area: area, task: task)
                    Divider()
                }
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(canAdd ? Palette.pet : Palette.mut)
                        .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
                        .accessibilityHidden(true)
                    TextField("Add a next step", text: $newTitle)
                        .font(Typo.body)
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit(add)
                    if canAdd {
                        TermMenu(term: newTerm) { newTerm = $0 }
                        Button("Add", action: add)
                            .font(Typo.body.weight(.semibold))
                            .frame(minHeight: Metrics.minTouch)
                    }
                }
            }
            ForEach(later, id: \.term) { group in
                groupTitle(group.term.title).padding(.top, 8)
                Card {
                    ForEach(group.tasks) { task in
                        TaskEditLine(area: area, task: task)
                        if task.id != group.tasks.last?.id { Divider() }
                    }
                }
            }
            Text(helper)
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
            if !area.doneTasks.isEmpty {
                DoneTasks(area: area)
            }
        }
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title)
            .font(Typo.small.weight(.semibold))
            .foregroundStyle(Palette.mut)
            .accessibilityAddTraits(.isHeader)
    }

    private var helper: String {
        if area.tasks.isEmpty {
            return area.kind == .fading
                ? "A one-off thing to do for this. It ranks in Where to focus with this area until you tick it off."
                : "One thing you could do to move this up. It ranks in Where to focus with this area until you tick it off."
        }
        return "Short-term steps rank in Where to focus with this area, and climb as a due date gets close. Medium- and long-term ones wait here until two weeks before a due date."
            + (area.tasks.contains { !$0.steps.isEmpty } ? " One you have broken down shows there as its next smaller step." : "")
    }

    private func add() {
        guard canAdd else { adding = false; return }
        let title = newTitle
        newTitle = ""
        Task { await model.addTask(to: area, title: title, due: nil, term: newTerm) }
    }
}

/// The next steps that have been ticked off, folded away: the latest five, and the rest on
/// request. A tick puts one back among the ones to do.
private struct DoneTasks: View {
    let area: Area
    @State private var isOpen = false
    @State private var showAll = false

    var body: some View {
        let done = area.doneTasks
        let shown = showAll ? done : Array(done.prefix(5))
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("Done")
                        .font(Typo.small.weight(.semibold))
                    Text("\(done.count)")
                        .font(Typo.small.monospacedDigit())
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .foregroundStyle(Palette.mut)
                .frame(minHeight: Metrics.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done: \(done.count)")
            .accessibilityValue(isOpen ? "expanded" : "collapsed")

            if isOpen {
                Card {
                    ForEach(shown) { task in
                        DoneTaskLine(area: area, task: task)
                        if task.id != shown.last?.id { Divider() }
                    }
                    if done.count > shown.count {
                        Divider()
                        Button("Show all \(done.count)") {
                            withAnimation(.easeInOut(duration: 0.2)) { showAll = true }
                        }
                        .font(Typo.body.weight(.medium))
                        .frame(minHeight: 28)
                    }
                }
            }
        }
    }
}

// MARK: - Notes

private struct PastNote: Identifiable {
    let id: String
    let date: String
    let text: String
}

/// Notes from check-ins, newest first: the latest three, and the rest on request.
private struct PastNotes: View {
    let notes: [PastNote]
    @State private var showAll = false

    var body: some View {
        let shown = showAll ? notes : Array(notes.prefix(3))
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes from check-ins").font(Typo.section).foregroundStyle(Palette.ink)
            Card {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, note in
                    if index > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CalendarDate.display(note.date))
                            .font(Typo.small.weight(.semibold))
                            .foregroundStyle(Palette.mut)
                        Text(note.text)
                            .font(Typo.body)
                            .foregroundStyle(Palette.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
                if notes.count > shown.count {
                    Divider()
                    Button("Show all \(notes.count)") {
                        withAnimation(.easeInOut(duration: 0.2)) { showAll = true }
                    }
                    .font(Typo.body.weight(.medium))
                    .frame(minHeight: 28)
                }
            }
        }
    }
}

#Preview {
    AreaPage(areaId: "love").environment(AppModel.preview())
}
