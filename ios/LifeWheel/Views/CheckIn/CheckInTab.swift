import LifeWheelCore
import SwiftUI

/// New or edit check-in (spec section 4, "Check-in").
struct CheckInTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasLoaded {
                    ProgressView()
                } else if model.tree.areas.isEmpty {
                    ContentUnavailableView {
                        Label("No areas yet", systemImage: "circle.dashed")
                    } description: {
                        Text("Add the areas of your life first, then rate them here.")
                    } actions: {
                        Button("Go to Areas") { model.tab = .areas }
                    }
                } else if let draft = model.draft {
                    CheckInForm(draft: draft)
                } else {
                    ProgressView()
                }
            }
            .background(Palette.bg)
            .navigationTitle(model.draft?.editingId == nil ? "New check-in" : "Edit check-in")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { model.ensureDraft() }
            .onChange(of: model.hasLoaded) { _, _ in model.ensureDraft() }
            .onChange(of: model.draft == nil) { _, isNil in if isNil { model.ensureDraft() } }
        }
    }
}

private struct CheckInForm: View {
    @Environment(AppModel.self) private var model
    let draft: CheckInDraft
    @State private var collapsed: Set<String> = []

    var body: some View {
        let tree = model.tree
        let live = draft.asCheckIn(tree: tree)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("For each area: how it is going (0–10) and how much it matters to you right now (0–5, where 0 means it doesn't count for now).")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)

                DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                    .font(Typo.body)

                ForEach(tree.tops) { top in
                    Card {
                        AreaInputRow(area: top, depth: 0, tree: tree, draft: draft, live: live,
                                     isCollapsed: collapsed.contains(top.id)) { toggle(top.id) }
                        if !collapsed.contains(top.id) {
                            ForEach(visibleDescendants(of: top, tree: tree)) { row in
                                AreaInputRow(area: row.area, depth: row.depth, tree: tree, draft: draft, live: live,
                                             isCollapsed: collapsed.contains(row.area.id)) { toggle(row.area.id) }
                            }
                        }
                        TextField("Note (optional)", text: noteBinding(top.id), axis: .vertical)
                            .lineLimit(1...4)
                            .font(Typo.body)
                            .padding(10)
                            .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
                            .accessibilityLabel("Note for \(top.name)")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Reflection").font(Typo.section).foregroundStyle(Palette.ink)
                    TextField("What changed since last time? What one thing will you do before the next check-in?",
                              text: reflectionBinding, axis: .vertical)
                        .lineLimit(3...10)
                        .font(Typo.body)
                        .padding(12)
                        .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
                }

                Button {
                    Task { await model.saveDraft() }
                } label: {
                    if model.isSaving { ProgressView() } else { Text("Save check-in") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isSaving)

                if model.draftDirty || draft.editingId != nil {
                    Button("Discard changes", role: .destructive) { model.discardDraft() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            DraftSummary(checkIn: live, previous: model.draftPrevious)
        }
    }

    /// Descendants of `top` in tree order, skipping the branches under collapsed areas.
    private func visibleDescendants(of top: Area, tree: AreaTree) -> [TreeRow] {
        var out: [TreeRow] = []
        var hiddenBelowDepth: Int?
        for row in tree.flattened(under: top.id) {
            if let d = hiddenBelowDepth {
                if row.depth > d { continue }
                hiddenBelowDepth = nil
            }
            out.append(row)
            if collapsed.contains(row.area.id) { hiddenBelowDepth = row.depth }
        }
        return out
    }

    private func toggle(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { CalendarDate.date(from: draft.date) ?? Date() },
            set: { newValue in model.updateDraft { $0.date = CalendarDate.string(from: newValue) } }
        )
    }

    private var reflectionBinding: Binding<String> {
        Binding(
            get: { draft.reflection },
            set: { newValue in model.updateDraft { $0.reflection = newValue } }
        )
    }

    private func noteBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { draft.notes[id] ?? "" },
            set: { newValue in model.updateDraft { $0.notes[id] = String(newValue.prefix(1000)) } }
        )
    }
}

/// Sticky summary: the draft's overall score and its change.
private struct DraftSummary: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn
    let previous: CheckIn?

    var body: some View {
        let o = model.tree.overall(checkIn)
        let po = model.tree.overall(previous)
        let change = (o != nil && po != nil) ? Format.change(o! - po!, oneDecimal: true) : nil
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Draft score").font(Typo.small).foregroundStyle(Palette.mut)
            Text(Format.overall(o)).font(Typo.section.monospacedDigit()).foregroundStyle(Palette.ink)
            if let change {
                Text(change)
                    .font(Typo.small.weight(.semibold))
                    .foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
            }
            Spacer()
            if model.draftDirty {
                Text("Unsaved").font(Typo.small).foregroundStyle(Palette.mut)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityElement(children: .combine)
    }
}

/// One area: name, a 0–10 slider (bottom-level) or the computed score (parents), and importance 0–5.
private struct AreaInputRow: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let depth: Int
    let tree: AreaTree
    let draft: CheckInDraft
    let live: CheckIn
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        let hasKids = tree.hasKids(area.id)
        HStack(spacing: 0) {
            if depth > 0 {
                Rectangle()
                    .fill(Palette.line)
                    .frame(width: 1)
                    .padding(.leading, CGFloat(depth - 1) * 14)
                    .padding(.trailing, 12)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    if hasKids {
                        Button(action: onToggle) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.right")
                                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                                    .imageScale(.small)
                                Text(area.name).fontWeight(depth == 0 ? .semibold : .medium)
                            }
                            .foregroundStyle(Palette.ink)
                            .frame(minHeight: Metrics.minTouch)
                        }
                        .accessibilityLabel(area.name)
                        .accessibilityValue(isCollapsed ? "collapsed" : "expanded")
                        .accessibilityHint("Shows or hides its sub-areas")
                    } else {
                        Text(area.name)
                            .fontWeight(depth == 0 ? .semibold : .regular)
                            .foregroundStyle(Palette.ink)
                    }
                    Spacer()
                    Text(Format.score(hasKids ? tree.score(live, area) : Optional(draft.score(of: area))))
                        .font(Typo.section.monospacedDigit())
                        .foregroundStyle(hasKids ? Palette.mut : Palette.ink)
                        .accessibilityLabel(hasKids ? "Computed score \(Format.score(tree.score(live, area)))" : "")
                        .accessibilityHidden(!hasKids)
                }
                .font(Typo.body)

                if !hasKids {
                    Slider(value: scoreBinding, in: 0...10, step: 1) {
                        Text("Score for \(area.name)")
                    } minimumValueLabel: {
                        Text("0").font(Typo.small).foregroundStyle(Palette.mut)
                    } maximumValueLabel: {
                        Text("10").font(Typo.small).foregroundStyle(Palette.mut)
                    }
                    .tint(Palette.pet)
                    .accessibilityValue("\(Int(draft.score(of: area))) out of 10")
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Importance").font(Typo.small).foregroundStyle(Palette.mut)
                    Picker("Importance of \(area.name)", selection: importanceBinding) {
                        ForEach(0...5, id: \.self) { n in
                            Text("\(n)").tag(n)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding(.vertical, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var scoreBinding: Binding<Double> {
        Binding(
            get: { draft.score(of: area) },
            set: { newValue in
                model.updateDraft { $0.scores[area.id] = min(10, max(0, newValue.rounded())) }
            }
        )
    }

    private var importanceBinding: Binding<Int> {
        Binding(
            get: { draft.importance(of: area) },
            set: { newValue in model.updateDraft { $0.importance[area.id] = newValue } }
        )
    }
}

#Preview {
    let model = AppModel.preview(tab: .checkIn)
    return CheckInTab().environment(model)
}
