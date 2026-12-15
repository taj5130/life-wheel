import LifeWheelCore
import SwiftUI

/// New or edit check-in (spec section 4, "Check-in"): a stepper with one top-level area per step,
/// then a Review step. The draft and the step live in `AppModel`, so both survive tab changes.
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
                } else if model.checkInMode == nil {
                    ModePicker()
                } else if let draft = model.draft {
                    CheckInStepper(draft: draft)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.bg)
            .navigationTitle(model.draft?.editingId == nil ? "New check-in" : "Edit check-in")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                model.ensureDraft()
                model.followFadingInDraft()
            }
            .onChange(of: model.hasLoaded) { _, _ in model.ensureDraft() }
            .onChange(of: model.draft == nil) { _, isNil in if isNil { model.ensureDraft() } }
        }
    }
}

// MARK: - Mode picker

private struct ModePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let suggested = model.suggestedMode
        let days = model.daysSinceLast
        let focusCount = model.focusTops.count
        let topCount = model.tree.tops.count

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let days {
                    Text(days == 0 ? "Last check-in today"
                         : days == 1 ? "Last check-in yesterday"
                         : "Last check-in \(days) days ago")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }

                modeCard(
                    mode: .full,
                    icon: "list.bullet.clipboard",
                    title: "Full check-in",
                    description: "Every area, one step at a time. \(topCount) steps.",
                    suggested: suggested == .full
                )

                modeCard(
                    mode: .quick,
                    icon: "bolt",
                    title: "Quick scores",
                    description: "Update scores on one screen, skip importance and notes.",
                    suggested: suggested == .quick
                )

                if focusCount > 0 && focusCount < topCount {
                    modeCard(
                        mode: .focused,
                        icon: "scope",
                        title: "Focus areas only",
                        description: "\(focusCount) area\(focusCount == 1 ? "" : "s") that need attention right now.",
                        suggested: suggested == .focused
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("New check-in")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                Text("How do you want to check in?")
                    .font(Typo.title)
                    .foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.bg)
        }
    }

    private func modeCard(mode: CheckInMode, icon: String, title: String, description: String, suggested: Bool) -> some View {
        Button {
            model.checkInMode = mode
            model.ensureDraft()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(suggested ? Palette.pet : Palette.mut)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(Typo.body.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        if suggested {
                            Text("Suggested")
                                .font(Typo.small.weight(.medium))
                                .foregroundStyle(Palette.pet)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Palette.pet.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(description)
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                    .strokeBorder(suggested ? Palette.pet.opacity(0.4) : Palette.line, lineWidth: suggested ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(suggested ? "Suggested. " + description : description)
    }
}

// MARK: - Stepper

private struct CheckInStepper: View {
    @Environment(AppModel.self) private var model
    let draft: CheckInDraft

    /// The row whose 0–5 importance control is showing (one at a time).
    @State private var openImportance: String?
    /// Top-level areas whose note field was opened with "+ Add note".
    @State private var openNotes: Set<String> = []
    /// Parents inside a step whose sub-areas are hidden.
    @State private var collapsed: Set<String> = []
    @FocusState private var noteFocused: Bool
    @AccessibilityFocusState private var titleFocused: Bool

    private var mode: CheckInMode { model.checkInMode ?? .full }

    /// The top-level areas shown as steps, filtered by mode.
    private var tops: [Area] {
        switch mode {
        case .full, .quick: return model.tree.tops
        case .focused: return model.focusTops
        }
    }

    /// Index of the Review step (quick mode has 0 area steps, so review is at 0).
    private var reviewIndex: Int { mode == .quick ? 0 : tops.count }
    private var step: Int { min(max(0, model.checkInStep), reviewIndex) }

    var body: some View {
        let tree = model.tree
        let live = draft.asCheckIn(tree: tree)

        Group {
            if mode == .quick {
                quickBody(tree: tree, live: live)
            } else {
                let top: Area? = step < reviewIndex ? tops[step] : nil
                steppedBody(top: top, tree: tree, live: live)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: Stepped body (full / focused)

    private func steppedBody(top: Area?, tree: AreaTree, live: CheckIn) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let top {
                    areaStep(top, tree: tree, live: live)
                } else {
                    ReviewStep(draft: draft, live: live, onJump: { treeIndex in
                        // Map tree.tops index to our filtered tops index.
                        if mode == .focused, model.tree.tops.indices.contains(treeIndex) {
                            let areaId = model.tree.tops[treeIndex].id
                            if let i = tops.firstIndex(where: { $0.id == areaId }) { go(i) }
                        } else {
                            go(treeIndex)
                        }
                    })
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        // A new step starts at the top.
        .id(step)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { header(top: top, tree: tree, live: live) }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    }

    // MARK: Quick body

    private func quickBody(tree: AreaTree, live: CheckIn) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if model.checkInStep == 0 {
                    quickScores(tree: tree, live: live)
                } else {
                    ReviewStep(draft: draft, live: live, onJump: { _ in model.checkInStep = 0 })
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .id(model.checkInStep)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { quickHeader(tree: tree, live: live) }
        .safeAreaInset(edge: .bottom, spacing: 0) { quickBottomBar }
    }

    @ViewBuilder
    private func quickScores(tree: AreaTree, live: CheckIn) -> some View {
        ForEach(Array(tree.tops.enumerated()), id: \.element.id) { index, top in
            if index > 0 {
                Rectangle().fill(Palette.line).frame(height: 1).padding(.vertical, 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(top.name)
                        .font(Typo.body.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 4)
                    Text(Format.score(tree.score(live, top)))
                        .font(Typo.section.monospacedDigit())
                        .foregroundStyle(Palette.ink)
                }
                if tree.hasKids(top.id) {
                    quickLeaves(under: top, tree: tree, live: live)
                } else {
                    ScoreSlider(area: top, value: draft.score(of: top), binding: scoreBinding(top), style: style(top), tenLines: 1)
                }
            }
            .opacity(tree.importance(live, top) == 0 ? 0.55 : 1)
        }
    }

    @ViewBuilder
    private func quickLeaves(under top: Area, tree: AreaTree, live: CheckIn) -> some View {
        let leaves = tree.flattened(under: top.id).filter { !tree.hasKids($0.area.id) }
        ForEach(leaves) { row in
            HStack(spacing: 0) {
                if row.depth > 1 {
                    Rectangle()
                        .fill(Palette.pet.opacity(0.3))
                        .frame(width: 2)
                        .padding(.leading, CGFloat(row.depth - 2) * 12)
                        .padding(.trailing, 12)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 8) {
                        LinkedName(name: row.area.name, isLink: row.isLink)
                            .font(Typo.body)
                            .foregroundStyle(Palette.ink)
                        Spacer(minLength: 4)
                        Text(Format.score(draft.score(of: row.area)))
                            .font(Typo.body.monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .frame(minWidth: 28, alignment: .trailing)
                    }
                    ScoreSlider(area: row.area, value: draft.score(of: row.area), binding: scoreBinding(row.area),
                                style: style(row.area), tenLines: 1)
                }
                .opacity(Double(draft.importance(of: row.area)) == 0 ? 0.55 : 1)
            }
        }
    }

    private func quickHeader(tree: AreaTree, live: CheckIn) -> some View {
        let isReview = model.checkInStep > 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                (Text(draft.editingId == nil ? "New check-in" : "Edit check-in")
                    + Text(" · Quick").foregroundColor(Palette.pet)
                    + (model.draftDirty ? Text(" · Unsaved").foregroundColor(Palette.acc) : Text("")))
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                Spacer(minLength: 8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(isReview ? "Review" : "Scores")
                    .font(Typo.title)
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                if !isReview, let o = tree.overall(live) {
                    Text(Format.overall(o))
                        .font(Typo.title.monospacedDigit())
                        .foregroundStyle(Palette.ink)
                }
            }
            ProgressView(value: isReview ? 1.0 : 0.5)
                .tint(Palette.pet)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.bg)
    }

    private var quickBottomBar: some View {
        HStack(spacing: 12) {
            if model.checkInStep > 0 {
                Button("Back") { model.checkInStep = 0 }
                    .buttonStyle(SecondaryButtonStyle())
                Button {
                    Task { await model.saveDraft() }
                } label: {
                    if model.isSaving { ProgressView() } else { Text("Save check-in") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isSaving)
            } else {
                Button("Review") { model.checkInStep = 1 }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.bg)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.line).frame(height: 1)
        }
    }

    // MARK: Header

    private func header(top: Area?, tree: AreaTree, live: CheckIn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                (Text(draft.editingId == nil ? "New check-in" : "Edit check-in")
                    + (mode == .focused ? Text(" · Focus").foregroundColor(Palette.acc) : Text(""))
                    + (model.draftDirty ? Text(" · Unsaved").foregroundColor(Palette.acc) : Text("")))
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                Spacer(minLength: 8)
                jumpMenu(tree: tree, live: live)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(top?.name ?? "Review")
                    .font(Typo.title)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                Spacer(minLength: 8)
                if let top {
                    Text(Format.score(tree.score(live, top)))
                        .font(Typo.title.monospacedDigit())
                        .foregroundStyle(Palette.ink)
                        .accessibilityLabel("\(top.name) score")
                        .accessibilityValue(Format.score(tree.score(live, top)))
                }
            }
            ProgressView(value: Double(step + 1), total: Double(reviewIndex + 1))
                .tint(Palette.pet)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.bg)
    }

    /// "2 of 8 ⌄": every top-level area with its current score, plus "Review and save".
    private func jumpMenu(tree: AreaTree, live: CheckIn) -> some View {
        Menu {
            ForEach(Array(tops.enumerated()), id: \.element.id) { index, area in
                Button {
                    go(index)
                } label: {
                    Text(area.name)
                    Text(jumpSubtitle(area, index: index, tree: tree, live: live))
                }
            }
            Divider()
            Button {
                go(reviewIndex)
            } label: {
                Text("Review and save")
                if step == reviewIndex { Text("Current step") }
            }
        } label: {
            HStack(spacing: 4) {
                Text(step < reviewIndex ? "\(step + 1) of \(reviewIndex)" : "Review")
                    .monospacedDigit()
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
            .font(Typo.body.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Palette.pane, in: Capsule())
            .frame(minHeight: Metrics.minTouch)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(step < reviewIndex ? "Area \(step + 1) of \(reviewIndex)" : "Review")
        .accessibilityHint("Jump to another step")
    }

    private func jumpSubtitle(_ area: Area, index: Int, tree: AreaTree, live: CheckIn) -> String {
        var parts: [String] = []
        if index == step { parts.append("Current step") }
        parts.append("Score \(Format.score(tree.score(live, area)))")
        if tree.importance(live, area) == 0 { parts.append("not counted") }
        return parts.joined(separator: " · ")
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button("Back") { go(step - 1) }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(step == 0)
                .opacity(step == 0 ? 0.5 : 1)
            if step < reviewIndex {
                Button(step == reviewIndex - 1 ? "Review" : "Next") { go(step + 1) }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                Button {
                    Task { await model.saveDraft() }
                } label: {
                    if model.isSaving { ProgressView() } else { Text("Save check-in") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isSaving)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.bg)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.line).frame(height: 1)
        }
    }

    private func go(_ index: Int) {
        openImportance = nil
        noteFocused = false
        model.checkInStep = max(0, min(reviewIndex, index))
        titleFocused = true
    }

    // MARK: Area step

    @ViewBuilder
    private func areaStep(_ top: Area, tree: AreaTree, live: CheckIn) -> some View {
        let isLeaf = !tree.hasKids(top.id)

        // The step's own area: its importance chip and slider when it has no sub-areas; otherwise
        // the importance its sub-areas give it.
        VStack(alignment: .leading, spacing: 8) {
            if isLeaf {
                ImportanceChip(area: top, value: draft.importance(of: top), isOpen: openImportance == top.id) {
                    toggleImportance(top.id)
                }
                if openImportance == top.id {
                    ImportancePicker(area: top, selection: importanceBinding(top))
                }
                ScoreSlider(area: top, value: draft.score(of: top), binding: scoreBinding(top), style: style(top), tenLines: 4)
            } else {
                DerivedImportance(area: top, value: tree.importance(live, top))
                TenHint(area: top, lines: 4)
            }
        }
        .opacity(tree.importance(live, top) == 0 ? 0.55 : 1)
        .padding(.bottom, 8)

        if !isLeaf {
            ForEach(visibleDescendants(of: top, tree: tree)) { row in
                Rectangle().fill(Palette.line).frame(height: 1)
                StepRow(
                    area: row.area,
                    isLink: row.isLink,
                    depth: row.depth,
                    hasKids: tree.hasKids(row.area.id),
                    score: tree.hasKids(row.area.id) ? tree.score(live, row.area) : Optional(draft.score(of: row.area)),
                    importance: tree.hasKids(row.area.id) ? tree.importance(live, row.area) : Double(draft.importance(of: row.area)),
                    style: style(row.area),
                    isCollapsed: collapsed.contains(row.area.id),
                    isImportanceOpen: openImportance == row.area.id,
                    onToggleCollapsed: { toggleCollapsed(row.area.id) },
                    onToggleImportance: { toggleImportance(row.area.id) },
                    importanceBinding: importanceBinding(row.area),
                    scoreBinding: scoreBinding(row.area)
                )
            }
            Rectangle().fill(Palette.line).frame(height: 1)
        }

        noteField(top)
            .padding(.top, 12)
    }

    @ViewBuilder
    private func noteField(_ top: Area) -> some View {
        let text = draft.notes[top.id] ?? ""
        if openNotes.contains(top.id) || !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Note on \(top.name)")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                    .accessibilityHidden(true)
                TextField("", text: noteBinding(top.id), axis: .vertical)
                    .lineLimit(2...6)
                    .font(Typo.body)
                    .focused($noteFocused)
                    .padding(10)
                    .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
                    .accessibilityLabel("Note on \(top.name)")
            }
        } else {
            Button {
                openNotes.insert(top.id)
                // Focus once the field exists.
                Task {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    noteFocused = true
                }
            } label: {
                Text("+ Add note")
                    .font(Typo.body.weight(.medium))
                    .foregroundStyle(Palette.pet)
                    .frame(minHeight: Metrics.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add note on \(top.name)")
        }
    }

    // MARK: State helpers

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

    /// A new check-in does not rate an area that fades: it records where it stands.
    private func style(_ area: Area) -> RatingStyle {
        guard area.kind == .fading, draft.editingId == nil else { return .slider }
        return draft.followsFading(area, now: Date()) ? .due : .sliderAndDue
    }

    private func toggleCollapsed(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
    }

    private func toggleImportance(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            openImportance = openImportance == id ? nil : id
        }
    }

    private func importanceBinding(_ area: Area) -> Binding<Int> {
        Binding(
            get: { draft.importance(of: area) },
            set: { newValue in
                model.updateDraft { $0.importance[area.id] = newValue }
                // Picking a value closes the control.
                withAnimation(.easeInOut(duration: 0.15)) { openImportance = nil }
            }
        )
    }

    private func scoreBinding(_ area: Area) -> Binding<Double> {
        Binding(
            get: { draft.score(of: area) },
            set: { newValue in
                model.updateDraft { $0.scores[area.id] = min(10, max(0, newValue.rounded())) }
            }
        )
    }

    private func noteBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { draft.notes[id] ?? "" },
            set: { newValue in model.updateDraft { $0.notes[id] = String(newValue.prefix(1000)) } }
        )
    }
}

// MARK: - Rows

/// A row inside a step: a bottom-level area (name, chip, score, slider) or a parent group header
/// (collapse chevron, the importance its sub-areas give it, live score). Indented with a thin rule below the first level.
private struct StepRow: View {
    let area: Area
    /// Shown here as a link from another area (rated once; the value is the same in both places).
    var isLink = false
    /// 1 for the step area's children.
    let depth: Int
    let hasKids: Bool
    let score: Double?
    /// Rated for a bottom-level area, worked out for a parent.
    let importance: Double
    /// How a bottom-level area is filled in.
    var style: RatingStyle = .slider
    let isCollapsed: Bool
    let isImportanceOpen: Bool
    let onToggleCollapsed: () -> Void
    let onToggleImportance: () -> Void
    let importanceBinding: Binding<Int>
    let scoreBinding: Binding<Double>

    var body: some View {
        HStack(spacing: 0) {
            if depth > 1 {
                Rectangle()
                    .fill(Palette.pet.opacity(0.3))
                    .frame(width: 2)
                    .padding(.leading, CGFloat(depth - 2) * 12)
                    .padding(.trailing, 12)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    if hasKids {
                        Button(action: onToggleCollapsed) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.down")
                                    .imageScale(.small)
                                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(area.name)
                                        .multilineTextAlignment(.leading)
                                    Text("importance \(Format.importance(importance))")
                                        .font(Typo.small)
                                        .foregroundStyle(Palette.mut)
                                }
                            }
                            .foregroundStyle(Palette.ink)
                            .frame(minHeight: Metrics.minTouch)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(area.name), importance \(Format.importance(importance)) from its sub-areas")
                        .accessibilityValue(isCollapsed ? "collapsed" : "expanded")
                        .accessibilityHint("Shows or hides its sub-areas")
                    } else {
                        LinkedName(name: area.name, isLink: isLink)
                            .foregroundStyle(Palette.ink)
                            .frame(minHeight: Metrics.minTouch, alignment: .leading)
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: 4)
                    if !hasKids {
                        ImportanceChip(area: area, value: Int(importance), isOpen: isImportanceOpen, onTap: onToggleImportance)
                    }
                    // Spoken where no slider says it: a parent, and an area that is not rated.
                    Text(Format.score(score))
                        .font(Typo.section.monospacedDigit())
                        .foregroundStyle(hasKids ? Palette.mut : Palette.ink)
                        .frame(minWidth: 28, alignment: .trailing)
                        .accessibilityLabel(hasKids || style == .due ? "\(area.name) score" : "")
                        .accessibilityValue(hasKids || style == .due ? Format.score(score) : "")
                        .accessibilityHidden(!hasKids && style != .due)
                }
                .font(Typo.body)

                if isImportanceOpen && !hasKids {
                    ImportancePicker(area: area, selection: importanceBinding)
                }
                if !hasKids {
                    ScoreSlider(area: area, value: score ?? 5, binding: scoreBinding, style: style)
                } else if !isCollapsed {
                    TenHint(area: area)
                }
            }
            .padding(.vertical, 4)
            .opacity(importance == 0 ? 0.55 : 1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Importance 4, from its sub-areas": a parent's importance, which is worked out, not chosen.
private struct DerivedImportance: View {
    let area: Area
    let value: Double

    var body: some View {
        Text(value == 0
             ? "Importance 0: every sub-area is at 0"
             : "Importance \(Format.importance(value)), from its sub-areas")
            .font(Typo.small.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Palette.mut)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(Capsule().strokeBorder(Palette.line))
            .frame(minHeight: Metrics.minTouch)
            .accessibilityLabel("Importance of \(area.name)")
            .accessibilityValue("\(Format.importance(value)), the average of its sub-areas")
    }
}

/// "Importance N": tapping it shows the 0–5 control for that row only.
private struct ImportanceChip: View {
    let area: Area
    let value: Int
    let isOpen: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text("Importance \(value)")
                .font(Typo.small.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(isOpen ? Palette.bg : Palette.mut)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isOpen ? Palette.ink : Palette.pane, in: Capsule())
                .frame(minHeight: Metrics.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Importance of \(area.name)")
        .accessibilityValue(valueDescription)
        .accessibilityHint(isOpen ? "Hides the importance choices" : "Shows importance choices from 0 to 5")
    }
}

private extension ImportanceChip {
    var valueDescription: String {
        let state = isOpen ? "expanded" : "collapsed"
        return value == 0 ? "0, not counted, \(state)" : "\(value), \(state)"
    }
}

private struct ImportancePicker: View {
    let area: Area
    let selection: Binding<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Importance of \(area.name)", selection: selection) {
                ForEach(0...5, id: \.self) { n in
                    Text("\(n)").tag(n)
                }
            }
            .pickerStyle(.segmented)
            Text("0 = not counted for now")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
        }
        .padding(.bottom, 4)
    }
}

/// How a bottom-level area is filled in during a check-in.
private enum RatingStyle {
    /// Rated with the slider.
    case slider
    /// Fades but has never been done, so there is nothing to follow yet: rated for now, with "Did it".
    case sliderAndDue
    /// Fades and has been done, in a new check-in: not rated. The check-in records where it stands
    /// (`CheckInDraft.followFading`); the row says when it is due and has "Did it".
    case due
}

private struct ScoreSlider: View {
    let area: Area
    let value: Double
    let binding: Binding<Double>
    var style: RatingStyle = .slider
    /// Lines of the area's "what a 10 looks like" shown under the slider before it is tapped.
    var tenLines = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if style != .due {
                Slider(value: binding, in: 0...10, step: 1) {
                    Text("Score for \(area.name)")
                }
                .tint(Palette.pet)
                .accessibilityLabel(area.name)
                .accessibilityValue("\(Int(value)) out of 10")
                // Pulled up towards its slider, so it reads as part of this area and not the next.
                TenHint(area: area, lines: tenLines)
                    .padding(.top, -3)
            }
            if style != .slider {
                FadingLine(area: area)
            }
        }
    }
}

/// What a 10 looks like for the area (written on its page), so each rating is made against the same
/// picture. A line or two; tapping shows all of it. Nothing when the area has none.
private struct TenHint: View {
    let area: Area
    /// Lines shown before it is tapped.
    var lines = 2
    @State private var expanded = false

    var body: some View {
        if area.kind != .fading, !area.ten.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("10")
                    .font(Typo.small.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Palette.pet)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Palette.pet.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text(expanded ? area.ten : area.tenOneLine)
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                    .lineLimit(expanded ? nil : lines)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("What a 10 looks like for \(area.name)")
            .accessibilityValue(area.ten)
        }
    }
}

// MARK: - Review

/// What was ticked off since the last check-in, in the review: the latest six, and the rest on
/// request. Something to look back on before writing the reflection.
private struct DoneSince: View {
    let tree: AreaTree
    let items: [DoneItem]
    /// The date of the check-in they are counted from; nil for a first check-in.
    let since: String?
    @State private var showAll = false

    var body: some View {
        let shown = showAll ? items : Array(items.prefix(6))
        VStack(alignment: .leading, spacing: 0) {
            Text(since.map { "Done since \(CalendarDate.display($0))" } ?? "Done so far")
                .font(Typo.body.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 4)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Rectangle().fill(Palette.line).frame(height: 1) }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.up)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(Typo.body)
                            .foregroundStyle(Palette.ink)
                        Text(place(item))
                            .font(Typo.small)
                            .foregroundStyle(Palette.mut)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            }
            if items.count > shown.count {
                Rectangle().fill(Palette.line).frame(height: 1)
                Button("Show all \(items.count)") {
                    withAnimation(.easeInOut(duration: 0.2)) { showAll = true }
                }
                .font(Typo.body.weight(.medium))
                .frame(minHeight: Metrics.minTouch)
            }
        }
    }

    /// "Health & body › Sleep", and for a step the task it is part of: "… › Sort the bedroom".
    private func place(_ item: DoneItem) -> String {
        (tree.path(to: item.areaId).map(\.name) + [item.taskTitle].compactMap { $0 }).joined(separator: " › ")
    }
}

/// An area whose score or importance differs from the previous check-in.
private struct ReviewChange: Identifiable {
    let area: Area
    let top: Area
    let topIndex: Int
    let from: Double?
    let to: Double?
    /// Only bottom-level areas report an importance change (a parent's follows from them).
    let importanceFrom: Int
    let importanceTo: Int
    var id: String { area.id }
}

private struct ReviewStep: View {
    @Environment(AppModel.self) private var model
    let draft: CheckInDraft
    let live: CheckIn
    let onJump: (Int) -> Void

    var body: some View {
        let tree = model.tree
        let prev = model.draftPrevious
        let o = tree.overall(live)
        let po = tree.overall(prev)
        let change = (o != nil && po != nil) ? Format.change(o! - po!, oneDecimal: true) : nil
        let list = changes(tree: tree, previous: prev)

        VStack(alignment: .leading, spacing: 16) {
            DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                .font(Typo.body)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Overall").font(Typo.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(Format.overall(o)).font(Typo.bigNumber).foregroundStyle(Palette.ink)
                    if let change {
                        Text(change)
                            .font(Typo.body.weight(.semibold))
                            .foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
                    }
                }
                Text(prev.map { "vs \(Format.overall(po)) on \(CalendarDate.display($0.date))" } ?? "First check-in")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .accessibilityElement(children: .combine)

            if let prev {
                VStack(alignment: .leading, spacing: 0) {
                    Text(list.isEmpty
                         ? "No changes since \(CalendarDate.display(prev.date))"
                         : "Changed since \(CalendarDate.display(prev.date))")
                        .font(Typo.body.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Rectangle().fill(Palette.line).frame(height: 1) }
                        changeRow(item)
                    }
                }
            }

            let finished = done(tree: tree, since: prev)
            if !finished.isEmpty {
                DoneSince(tree: tree, items: finished, since: prev?.date)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Reflection").font(Typo.section).foregroundStyle(Palette.ink)
                TextField("What changed since last time? What one thing will you do before the next check-in?",
                          text: reflectionBinding, axis: .vertical)
                    .lineLimit(3...10)
                    .font(Typo.body)
                    .padding(12)
                    .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
                    .accessibilityLabel("Reflection")
            }

            if model.draftDirty || draft.editingId != nil {
                Button("Discard changes", role: .destructive) { model.discardDraft() }
                    .buttonStyle(SecondaryButtonStyle(foreground: Palette.acc))
            }
        }
    }

    /// What was ticked off between the check-in this one is compared with and this one (for a new
    /// check-in, up to now): tasks, and the smaller steps of tasks still open.
    private func done(tree: AreaTree, since prev: CheckIn?) -> [DoneItem] {
        func moment(_ c: CheckIn) -> Date? {
            ExportCodec.date(fromTimestamp: c.createdAt) ?? CalendarDate.date(from: c.date)
        }
        let edited = draft.editingId.flatMap { id in model.checkIns.first { $0.id == id } }
        return tree.done(after: prev.flatMap(moment), until: edited.flatMap(moment))
    }

    private func changeRow(_ item: ReviewChange) -> some View {
        let scoreDelta: String? = {
            guard let f = item.from, let t = item.to else { return nil }
            return Format.change(t - f)
        }()
        let importanceChanged = item.importanceFrom != item.importanceTo

        return Button {
            onJump(item.topIndex)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                (Text(item.area.name).foregroundColor(Palette.ink)
                    + (item.top.id != item.area.id
                        ? Text(" · \(item.top.name)").font(Typo.small).foregroundColor(Palette.mut)
                        : Text("")))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if let scoreDelta {
                        Text("\(Format.score(item.from)) → \(Format.score(item.to)) ").foregroundColor(Palette.mut)
                            + Text(scoreDelta).bold().foregroundColor(scoreDelta.hasPrefix("+") ? Palette.up : Palette.acc)
                    }
                    if importanceChanged {
                        Text("importance \(item.importanceFrom) → \(item.importanceTo)")
                            .foregroundStyle(Palette.mut)
                    }
                }
                .font(Typo.small)
            }
            .font(Typo.body)
            .frame(minHeight: Metrics.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changeDescription(item, scoreDelta: scoreDelta))
        .accessibilityHint("Opens its step to edit")
    }

    private func changeDescription(_ item: ReviewChange, scoreDelta: String?) -> String {
        var parts = [item.area.name]
        if item.top.id != item.area.id { parts[0] += " in \(item.top.name)" }
        if scoreDelta != nil {
            parts.append("score \(Format.score(item.from)) to \(Format.score(item.to))")
        }
        if item.importanceFrom != item.importanceTo {
            parts.append("importance \(item.importanceFrom) to \(item.importanceTo)")
        }
        return parts.joined(separator: ", ")
    }

    /// Areas (in tree order) whose score, to one decimal, or importance differs from `previous`.
    private func changes(tree: AreaTree, previous: CheckIn?) -> [ReviewChange] {
        guard let previous else { return [] }
        var out: [ReviewChange] = []
        var seen: Set<String> = []
        for (index, top) in tree.tops.enumerated() {
            // A linked area is listed once, under the first area it is in.
            for area in [top] + tree.descendants(of: top.id) where seen.insert(area.id).inserted {
                let s = tree.score(live, area)
                let ps = tree.score(previous, area)
                let rated = !tree.hasKids(area.id)
                let w = rated ? tree.ownImportance(live, area) : 0
                let pw = rated ? tree.ownImportance(previous, area) : 0
                var scoreChanged = false
                if let s, let ps { scoreChanged = Format.round1(s) != Format.round1(ps) }
                if scoreChanged || w != pw {
                    out.append(ReviewChange(
                        area: area, top: top, topIndex: index, from: ps, to: s,
                        importanceFrom: pw, importanceTo: w
                    ))
                }
            }
        }
        return out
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
}

#Preview("Step") {
    let model = AppModel.preview(tab: .checkIn)
    return CheckInTab().environment(model)
}

#Preview("Review") {
    let model = AppModel.preview(tab: .checkIn)
    model.ensureDraft()
    model.checkInStep = model.tree.tops.count
    return CheckInTab().environment(model)
}

/// An area's name, with a link mark when it is shown under an area it does not belong to.
private struct LinkedName: View {
    let name: String
    let isLink: Bool

    var body: some View {
        if isLink {
            (Text(Image(systemName: "link")).foregroundColor(Palette.pet) + Text(" ") + Text(name))
                .accessibilityLabel("\(name), linked")
        } else {
            Text(name)
        }
    }
}
