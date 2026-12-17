import LifeWheelCore
import SwiftUI

/// The area tree editor (spec section 4, "Areas"): a compact tree, collapsed by default. Tap a name
/// to rename it inline; "⋯" adds a sub-area, moves the area within its siblings or removes it
/// (archive, with confirmation when it has sub-areas, and Undo).
struct AreasTab: View {
    @Environment(AppModel.self) private var model
    @State private var pendingRemoval: Area?
    /// Areas whose sub-areas are showing.
    @State private var expanded: Set<String> = []
    /// The area whose name is being edited.
    @State private var editingId: String?
    /// The row just added: its placeholder name is selected so typing replaces it.
    @State private var newRowId: String?
    /// The area choosing which other areas it also shows under.
    @State private var linking: Area?
    /// The area choosing a new parent.
    @State private var moving: Area?
    /// The area whose tasks are open.
    @State private var taskArea: Area?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Text("Tap a name to rename. Tap Edit to drag areas around, even into another area. ⋯ has the rest.")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                    .listRowSeparator(.hidden)

                if model.hasLoaded && model.tree.areas.isEmpty {
                    Text("No areas yet. Add one to begin.")
                        .font(Typo.body)
                        .foregroundStyle(Palette.mut)
                    Button("Start with suggested areas") {
                        Task { await model.createStarterAreas() }
                    }
                    .frame(minHeight: Metrics.minTouch)
                }

                ForEach(visibleRows) { row in
                    AreaEditRow(
                        area: row.area,
                        depth: row.depth,
                        subAreaCount: model.tree.kidsOf(row.area.id).count,
                        isExpanded: expanded.contains(row.id),
                        isEditing: editingId == row.id,
                        selectsAllOnFocus: newRowId == row.id,
                        isFirst: isFirst(row.area),
                        isLast: isLast(row.area),
                        linkedFrom: row.isLink ? model.tree.parentOf(row.area) : nil,
                        alsoUnder: row.isLink ? [] : model.tree.linkedParents(of: row.area.id),
                        onToggle: { toggle(row.id) },
                        onRename: { editingId = row.id },
                        onEndRename: { if editingId == row.id { editingId = nil; newRowId = nil } },
                        onAddSubArea: { addSubArea(to: row) },
                        onLink: { linking = row.area },
                        onMoveTo: { moving = row.area },
                        onTasks: { taskArea = row.area },
                        onUnlink: { unlink(row) },
                        onRemove: { row.isLink ? unlink(row) : requestRemoval(row.area) }
                    )
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                    .moveDisabled(row.isLink)
                }
                .onMove(perform: moveRows)

                Button {
                    Task { await model.addArea(parentId: nil) }
                } label: {
                    Label("Add area", systemImage: "plus.circle.fill")
                        .font(Typo.body.weight(.semibold))
                        .frame(minHeight: Metrics.minTouch)
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .task(id: editingId) {
                // Once the keyboard is up, bring the row being named above it.
                guard let id = editingId else { return }
                try? await Task.sleep(for: .milliseconds(550))
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
            }
            .navigationTitle("Areas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { EditButton() }
            .refreshable { await model.reload() }
            .sheet(item: $linking) { area in
                LinkPicker(area: area) { parent in expandDown(to: parent.id) }
            }
            .sheet(item: $taskArea) { area in
                TasksSheet(areaId: area.id)
            }
            .sheet(item: $moving) { area in
                MovePicker(area: area) { parentId in
                    if let parentId { expandDown(to: parentId) }
                    Task { await model.moveArea(area, to: parentId, at: .max) }
                }
            }
            .onAppear { takePendingFocus(model.pendingFocusAreaId) }
            .onChange(of: model.pendingFocusAreaId) { _, id in takePendingFocus(id) }
            .confirmationDialog(
                removalTitle,
                isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                titleVisibility: .visible,
                presenting: pendingRemoval
            ) { area in
                Button("Remove", role: .destructive) {
                    Task { await model.removeArea(area) }
                }
            } message: { _ in
                Text("Past check-ins keep their history.")
            }
        }
    }

    /// Tree order, showing an area's sub-areas only when it is expanded.
    private var visibleRows: [TreeRow] {
        var out: [TreeRow] = []
        var hiddenBelowDepth: Int?
        for row in model.tree.flattened() {
            if let d = hiddenBelowDepth {
                if row.depth > d { continue }
                hiddenBelowDepth = nil
            }
            out.append(row)
            if model.tree.hasKids(row.area.id) && !expanded.contains(row.id) {
                hiddenBelowDepth = row.depth
            }
        }
        return out
    }

    /// Opens `id` and every area above it, so whatever is put under it shows straight away.
    private func expandDown(to id: String) {
        expanded.formUnion(model.tree.path(to: id).map { a in
            "/" + model.tree.path(to: a.id).map(\.id).joined(separator: "/")
        })
    }

    private var removalTitle: String {
        guard let area = pendingRemoval else { return "" }
        let n = model.tree.descendants(of: area.id).count
        return "Remove \(area.name) and its \(n) \(n == 1 ? "sub-area" : "sub-areas")?"
    }

    /// Its own siblings, without areas linked in from elsewhere.
    private func siblings(_ area: Area) -> [Area] {
        model.tree.level(model.tree.parentOf(area)?.id).filter { $0.parentId == area.parentId }
    }

    private func unlink(_ row: TreeRow) {
        guard let pid = row.parentId, let parent = model.tree.byId[pid] else { return }
        Task { await model.link(row.area, under: parent, on: false) }
    }

    private func isFirst(_ area: Area) -> Bool { siblings(area).first?.id == area.id }
    private func isLast(_ area: Area) -> Bool { siblings(area).last?.id == area.id }

    private func toggle(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    /// Adding a sub-area expands its parent; the new name field then takes focus.
    private func addSubArea(to row: TreeRow) {
        // The row and the rows above it, so the new row is visible.
        var path = ""
        for id in row.id.split(separator: "/") {
            path += "/" + id
            expanded.insert(path)
        }
        Task { await model.addArea(parentId: row.area.id) }
    }

    /// A newly added area (from `AppModel.addArea`) opens in rename mode.
    private func takePendingFocus(_ id: String?) {
        guard let id else { return }
        editingId = model.tree.flattened().first { $0.area.id == id && !$0.isLink }?.id ?? id
        newRowId = editingId
        model.pendingFocusAreaId = nil
    }

    private func requestRemoval(_ area: Area) {
        if model.tree.hasKids(area.id) {
            pendingRemoval = area
        } else {
            Task { await model.removeArea(area) }
        }
    }

    /// Drag-to-reorder, and to move between areas. Dropped right under an opened area, it becomes
    /// that area's first sub-area; anywhere else it joins the level of the row just above it.
    private func moveRows(from source: IndexSet, to destination: Int) {
        let rows = visibleRows
        guard let sourceIndex = source.first, rows.indices.contains(sourceIndex) else { return }
        let moved = rows[sourceIndex]
        // A link moves with the area it belongs to; dropping a row where it was is no move.
        guard !moved.isLink, destination != sourceIndex, destination != sourceIndex + 1 else { return }

        // The row the dropped one lands under (the moved row itself does not count).
        var aboveIndex = destination - 1
        if aboveIndex == sourceIndex { aboveIndex -= 1 }
        // Landing among its own sub-areas would put it inside itself.
        if aboveIndex >= 0, rows[aboveIndex].id.hasPrefix(moved.id + "/") {
            model.showToast("An area can't go inside itself.")
            return
        }

        let parentId: String?
        let index: Int
        if aboveIndex < 0 {
            parentId = nil
            index = 0
        } else {
            let above = rows[aboveIndex]
            if model.tree.hasKids(above.area.id) && expanded.contains(above.id) {
                parentId = above.area.id
                index = 0
            } else {
                parentId = above.parentId
                let own = model.tree.level(parentId).filter { $0.parentId == parentId && $0.id != moved.area.id }
                // Right after the row above, or (when that is a link) after the last of its own.
                index = (own.firstIndex { $0.id == above.area.id }).map { $0 + 1 } ?? own.count
            }
        }
        guard model.canMove(moved.area, under: parentId) else {
            model.showToast("An area can't go inside itself.")
            return
        }
        if let parentId, parentId != moved.area.parentId {
            expandPath(to: rows[aboveIndex].id, including: parentId == rows[aboveIndex].area.id)
        }
        Task { await model.moveArea(moved.area, to: parentId, at: index) }
    }

    /// Keeps the new parent open after a move, so the moved area stays in view.
    private func expandPath(to rowId: String, including last: Bool) {
        var parts = rowId.split(separator: "/").map(String.init)
        if !last { parts.removeLast() }
        var path = ""
        for id in parts {
            path += "/" + id
            expanded.insert(path)
        }
    }
}

/// One ~48pt row: disclosure chevron (when it has sub-areas), the name (tap to rename),
/// "N sub-areas" and the "⋯" menu.
private struct AreaEditRow: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let depth: Int
    let subAreaCount: Int
    let isExpanded: Bool
    let isEditing: Bool
    let selectsAllOnFocus: Bool
    let isFirst: Bool
    let isLast: Bool
    /// Shown here as a link: the area it really belongs to.
    let linkedFrom: Area?
    /// For its own row: the other areas it also shows under.
    let alsoUnder: [Area]
    let onToggle: () -> Void
    let onRename: () -> Void
    let onEndRename: () -> Void
    let onAddSubArea: () -> Void
    let onLink: () -> Void
    let onMoveTo: () -> Void
    let onTasks: () -> Void
    let onUnlink: () -> Void
    let onRemove: () -> Void

    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            if depth > 0 {
                Color.clear
                    .frame(width: CGFloat(depth) * 20, height: 1)
                    .accessibilityHidden(true)
            }
            chevron

            if isEditing {
                TextField("Area name", text: $name)
                    .font(nameFont)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { focused = false }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 36)
                    .background(Palette.pane, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel("Name of \(area.name)")
            } else {
                Button(action: onRename) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if linkedFrom != nil {
                                Image(systemName: "link")
                                    .font(Typo.small.weight(.semibold))
                                    .foregroundStyle(Palette.pet)
                            }
                            Text(area.name)
                                .font(nameFont)
                                .foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                            if subAreaCount > 0 {
                                Text(subAreaCount == 1 ? "1 sub-area" : "\(subAreaCount) sub-areas")
                                    .font(Typo.small)
                                    .foregroundStyle(Palette.mut)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        if let note = linkNote {
                            Text(note)
                                .font(Typo.small)
                                .foregroundStyle(Palette.mut)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, linkNote == nil ? 0 : 4)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel([area.name, subAreaCount > 0 ? "\(subAreaCount) sub-areas" : nil, linkNote]
                    .compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Renames it")
            }

            menu
        }
        .frame(minHeight: 48)
        .swipeActions(edge: .trailing) {
            if linkedFrom != nil {
                Button(action: onUnlink) {
                    Label("Unlink", systemImage: "link.badge.minus")
                }
                .tint(Palette.mut)
            } else {
                Button(role: .destructive, action: onRemove) {
                    Label("Remove", systemImage: "trash")
                }
            }
        }
        .task(id: isEditing) {
            guard isEditing else { return }
            name = area.name
            // Let the field (or a newly added row) settle before focusing it.
            try? await Task.sleep(for: .milliseconds(250))
            focused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            // A new area's "New area" is selected, so typing replaces it.
            guard isEditing, selectsAllOnFocus, let field = note.object as? UITextField else { return }
            DispatchQueue.main.async { field.selectAll(nil) }
        }
        .onChange(of: focused) { _, isFocused in
            // Losing focus saves, also when another row's name was tapped meanwhile.
            if !isFocused {
                commit()
                onEndRename()
            }
        }
    }

    /// "From Reading" on a link; "Also under Software engineering" on the area's own row; how long
    /// how often a fading area needs doing.
    private var linkNote: String? {
        if let from = linkedFrom { return "From \(from.name)" }
        var parts: [String] = []
        if area.kind == .fading && subAreaCount == 0 { parts.append("Fades · every \(FadingLength.title(area.everyDays))" + FadingLength.by(area.dueMinute)) }
        if area.kind == .practice && subAreaCount == 0 { parts.append("Practice · every \(FadingLength.title(area.everyDays))" + FadingLength.by(area.dueMinute)) }
        if !alsoUnder.isEmpty { parts.append("Also under " + ListFormatter.localizedString(byJoining: alsoUnder.map(\.name))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Score, Fades over time or Practice, and how often it needs doing. Each repeating type is a
    /// submenu of how often, so one tap sets both (a menu closes as soon as anything is picked).
    @ViewBuilder
    private var typeMenu: some View {
        Menu {
            Button {
                Task { await model.setKind(area, .score) }
            } label: {
                Label("Score", systemImage: area.kind == .score ? "checkmark" : AreaKind.score.symbol)
            }
            // A nested Menu (not a Picker, which can render as a plain row that applies and
            // closes on tap) so choosing the type opens its "every …" choices.
            ForEach([AreaKind.fading, .practice], id: \.self) { kind in
                let current = area.kind == kind ? FadingLength.nearest(area.everyDays) : nil
                Menu {
                    ForEach(FadingLength.choices, id: \.self) { d in
                        Button {
                            Task { await model.setKind(area, kind, everyDays: d) }
                        } label: {
                            if d == current {
                                Label("Every " + FadingLength.title(Double(d)), systemImage: "checkmark")
                            } else {
                                Text("Every " + FadingLength.title(Double(d)))
                            }
                        }
                    }
                } label: {
                    Label(kind.title, systemImage: area.kind == kind ? "checkmark" : kind.symbol)
                    if area.kind == kind { Text("Every " + FadingLength.title(area.everyDays)) }
                }
            }
        } label: {
            Label("Type: " + area.kind.title, systemImage: area.kind.symbol)
        }
        .disabled(subAreaCount > 0)
    }

    private var nameFont: Font {
        depth == 0 ? Typo.body.weight(.semibold) : Typo.body
    }

    @ViewBuilder
    private var chevron: some View {
        if subAreaCount > 0 {
            Button(action: onToggle) {
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .font(Typo.body.weight(.semibold))
                    .foregroundStyle(Palette.mut)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 32, height: Metrics.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Hide sub-areas of \(area.name)" : "Show sub-areas of \(area.name)")
            .accessibilityValue(isExpanded ? "expanded" : "collapsed")
        } else {
            Color.clear
                .frame(width: 32, height: 1)
                .accessibilityHidden(true)
        }
    }

    private var menu: some View {
        Menu {
            if let from = linkedFrom {
                Text("Belongs to \(from.name)")
                Button {
                    model.areaPageId = area.id
                } label: {
                    Label("Details…", systemImage: "info.circle")
                }
                Button(action: onUnlink) {
                    Label("Remove from here", systemImage: "link.badge.minus")
                }
            } else {
                ownMenu
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(Typo.body.weight(.semibold))
                .foregroundStyle(Palette.mut)
                .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for \(area.name)")
    }

    @ViewBuilder
    private var ownMenu: some View {
            Button {
                model.areaPageId = area.id
            } label: {
                Label("Details…", systemImage: "info.circle")
            }
            Button(action: onAddSubArea) {
                Label("Add sub-area", systemImage: "plus")
            }
            Button(action: onTasks) {
                Label(area.tasks.isEmpty ? "Add task…" : "Tasks (\(area.tasks.count))…", systemImage: "checklist")
            }
            Button {
                Task { await model.moveArea(area, by: -1) }
            } label: {
                Label("Move up", systemImage: "arrow.up")
            }
            .disabled(isFirst)
            Button {
                Task { await model.moveArea(area, by: 1) }
            } label: {
                Label("Move down", systemImage: "arrow.down")
            }
            .disabled(isLast)
            Button(action: onMoveTo) {
                Label("Move to…", systemImage: "arrow.turn.down.right")
            }
            typeMenu
            Button(action: onLink) {
                Label("Also show under…", systemImage: "link")
            }
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label("Remove", systemImage: "trash")
            }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != area.name else {
            name = area.name
            return
        }
        Task { await model.renameArea(area, to: trimmed) }
    }
}

/// "Also show under…": the other areas this one counts toward. It is still rated once.
private struct LinkPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let area: Area
    /// Called when it is linked under another area, so that area can open to show it.
    let onLink: (Area) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(candidates) { row in
                        let on = linked.contains(row.area.id)
                        Button {
                            if !on { onLink(row.area) }
                            Task { await model.link(current, under: row.area, on: !on) }
                        } label: {
                            HStack(spacing: 10) {
                                Text(row.area.name)
                                    .font(row.depth == 0 ? Typo.body.weight(.semibold) : Typo.body)
                                    .foregroundStyle(Palette.ink)
                                    .padding(.leading, CGFloat(row.depth) * 20)
                                Spacer()
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(on ? Palette.pet : Palette.line)
                            }
                            .frame(minHeight: Metrics.minTouch)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                } footer: {
                    Text("\(area.name) stays in \(home) and shows in each area you tick as well. You rate it once per check-in, and its score counts toward all of them.")
                }
            }
            .navigationTitle("Also show under")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// The area as it is now, links included.
    private var current: Area { model.tree.byId[area.id] ?? area }

    private var linked: Set<String> { Set(model.tree.linkedParents(of: area.id).map(\.id)) }

    private var home: String { model.tree.parentOf(current)?.name ?? "the top level" }

    /// Every area it could go under: not itself, not anything inside it, not its own parent.
    private var candidates: [TreeRow] {
        let inside = Set(model.tree.descendants(of: area.id).map(\.id))
        return model.tree.flattened().filter { row in
            !row.isLink && row.area.id != area.id && !inside.contains(row.area.id) && row.area.id != current.parentId
        }
    }
}

/// "Move to…": a new place for an area and everything under it.
private struct MovePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let area: Area
    let onPick: (String?) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(name: "Top level", depth: 0, id: nil, bold: true)
                    ForEach(candidates) { r in
                        row(name: r.area.name, depth: r.depth + 1, id: r.area.id, bold: r.depth == 0)
                    }
                } footer: {
                    Text("Everything under \(area.name) moves with it. Its past scores are kept.")
                }
            }
            .navigationTitle("Move \(area.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(name: String, depth: Int, id: String?, bold: Bool) -> some View {
        let here = id == area.parentId
        return Button {
            dismiss()
            onPick(id)
        } label: {
            HStack(spacing: 10) {
                Text(name)
                    .font(bold ? Typo.body.weight(.semibold) : Typo.body)
                    .foregroundStyle(here ? Palette.mut : Palette.ink)
                    .padding(.leading, CGFloat(depth) * 20)
                Spacer()
                if here {
                    Text("Now here")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }
            }
            .frame(minHeight: Metrics.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(here)
    }

    /// Anywhere but itself and what is inside it.
    private var candidates: [TreeRow] {
        model.tree.flattened().filter { !$0.isLink && model.canMove(area, under: $0.area.id) }
    }
}

#Preview {
    AreasTab().environment(AppModel.preview(tab: .areas))
}

/// An area's one-off tasks: add one (with an optional due date and a term), tick off, rename,
/// change the due date or the term. The short-term ones rank in the focus list with the area's
/// priority, pushed up as they come due.
private struct TasksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let areaId: String

    @State private var newTitle = ""
    @State private var hasDue = false
    @State private var newDue = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @State private var newTerm: TaskTerm = .short
    @State private var showDone = false
    @FocusState private var titleFocused: Bool

    private var area: Area? { model.tree.byId[areaId] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("New task", text: $newTitle)
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Toggle("Due date", isOn: $hasDue.animation())
                    if hasDue {
                        DatePicker("Due", selection: $newDue, displayedComponents: .date)
                    }
                    Picker("Term", selection: $newTerm) {
                        ForEach(TaskTerm.allCases) { term in Text(term.title).tag(term) }
                    }
                    Button(action: add) {
                        Label("Add task", systemImage: "plus.circle.fill").fontWeight(.semibold)
                    }
                    .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    Text("A short-term task is ranked in Where to focus with this area's priority, and climbs over the last two weeks before it is due. Medium- and long-term ones wait until those two weeks. Ticking a task off moves it to Done. For something that repeats, make an area that fades over time.")
                }

                if let area, !area.tasks.isEmpty {
                    // One "To do" list until something is kept for later; then a list for each term.
                    let split = area.tasks.contains { $0.term != .short }
                    ForEach(TaskTerm.allCases) { term in
                        let tasks = area.tasks.filter { $0.term == term }
                        if !tasks.isEmpty {
                            Section(split ? term.title : "To do") {
                                ForEach(tasks) { task in
                                    TaskEditLine(area: area, task: task)
                                }
                            }
                        }
                    }
                }
                if let area, !area.doneTasks.isEmpty {
                    let done = area.doneTasks
                    // Folded away; its lines sit level with the ones to do (a disclosure group
                    // would set them in).
                    Section {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showDone.toggle() }
                        } label: {
                            HStack {
                                Text("Done (\(done.count))").foregroundStyle(Palette.ink)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .imageScale(.small)
                                    .foregroundStyle(Palette.mut)
                                    .rotationEffect(.degrees(showDone ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(showDone ? "expanded" : "collapsed")
                        if showDone {
                            ForEach(done) { task in
                                DoneTaskLine(area: area, task: task)
                            }
                        }
                    }
                }
            }
            .navigationTitle(area?.name ?? "Tasks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { if area?.tasks.isEmpty ?? true { titleFocused = true } }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard let area else { return }
        let title = newTitle
        let due = hasDue ? CalendarDate.string(from: newDue) : nil
        newTitle = ""
        Task { await model.addTask(to: area, title: title, due: due, term: newTerm) }
    }
}

/// A task's term as a small menu at the end of its line: "Short", with the three to choose from.
/// On a task's own line the menu also deletes the task (ticking it would count it as done).
struct TermMenu: View {
    let term: TaskTerm
    let onPick: (TaskTerm) -> Void
    var onDelete: (() -> Void)? = nil

    var body: some View {
        Menu {
            ForEach(TaskTerm.allCases) { t in
                Button {
                    if t != term { onPick(t) }
                } label: {
                    if t == term {
                        Label(t.title, systemImage: "checkmark")
                    } else {
                        Text(t.title)
                    }
                }
            }
            if let onDelete {
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(term.shortTitle)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(Typo.small)
            .foregroundStyle(Palette.mut)
            // Never cut short: a menu can give its label a pixel less than it needs.
            .fixedSize()
            .frame(minHeight: Metrics.minTouch)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(term.title)
        .accessibilityHint(onDelete == nil ? "Changes when it is for" : "Changes when it is for, or deletes it")
    }
}

/// "Pick a date…" for a task's due date.
private struct DueDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var date: Date
    let onPick: (Date) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Due date", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Palette.pet)
                    .padding(.horizontal, 12)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onPick(date)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(500), .large])
    }
}

/// One task: a tick, its title (edit in place), its due date and its term. Used in the tasks sheet
/// and on the area's page.
struct TaskEditLine: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let task: AreaTask

    @State private var title = ""
    @State private var pickingDate = false
    /// "Break it down" was tapped: the line for a first smaller step is out.
    @State private var breakingDown = false
    /// A step typed here is on its way to being saved, so the line stays out meanwhile.
    @State private var addedStep = false
    @State private var newStep = ""
    @FocusState private var focused: Bool
    @FocusState private var addingStep: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    Task { await model.completeTask(task, in: area) }
                } label: {
                    Image(systemName: "circle")
                        .foregroundStyle(Palette.mut)
                        .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tick off \(task.title)")

                VStack(alignment: .leading, spacing: 2) {
                    // A long name wraps instead of being cut off; Return still ends the edit.
                    TextField("Task", text: $title, axis: .vertical)
                        .focused($focused)
                        .submitLabel(.done)
                        .onChange(of: title) { _, t in
                            if t.contains("\n") {
                                title = t.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
                                focused = false
                            }
                        }
                    // When it is due, then how far along it is, or the way to break it down: on
                    // one line where both fit, else on two.
                    if task.steps.isEmpty && breakingDown {
                        dueMenu
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                dueMenu
                                Text("·").font(Typo.small).foregroundStyle(Palette.mut).accessibilityHidden(true)
                                importanceMenu
                                Text("·").font(Typo.small).foregroundStyle(Palette.mut).accessibilityHidden(true)
                                stepsNote
                            }
                            HStack(spacing: 6) {
                                dueMenu
                                Text("·").font(Typo.small).foregroundStyle(Palette.mut).accessibilityHidden(true)
                                importanceMenu
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                dueMenu
                                importanceMenu
                                stepsNote
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TermMenu(term: task.term, onPick: setTerm) {
                    Task { await model.deleteTask(task, in: area) }
                }
            }
            if !task.steps.isEmpty || breakingDown {
                steps
            }
        }
        // In a list, the line under the row starts at the name (left to itself it starts at
        // the first plain text it finds, part-way along the due line).
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + Metrics.minTouch + 10 }
        .sheet(isPresented: $pickingDate) {
            DueDateSheet(title: task.title, date: task.due.flatMap { CalendarDate.date(from: $0) } ?? Date()) { date in
                let due = CalendarDate.string(from: date)
                Task { await model.changeTask(task.id, in: area) { $0.due = due } }
            }
        }
        .onAppear { title = task.title }
        .onChange(of: task.title) { _, t in title = t }
        // Leaving the field keeps the new name, as Return does.
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        // The same for a step being typed. Left empty with no steps yet, its line goes away again.
        .onChange(of: addingStep) { _, isFocused in
            guard !isFocused else { return }
            addStep()
            if task.steps.isEmpty, !addedStep { breakingDown = false }
        }
        .onChange(of: task.steps.isEmpty) { _, isEmpty in
            if !isEmpty {
                breakingDown = false
                addedStep = false
            }
        }
        .swipeActions {
            Button("Done") { Task { await model.completeTask(task, in: area) } }
                .tint(Palette.up)
            Button("Delete", role: .destructive) { Task { await model.deleteTask(task, in: area) } }
        }
    }

    private var dueMenu: some View {
        Menu {
            Button("No due date") { setDue(nil) }
            Button("Today") { setDue(0) }
            Button("Tomorrow") { setDue(1) }
            Button("In a week") { setDue(7) }
            Button("In two weeks") { setDue(14) }
            Button("In a month") { setDue(30) }
            Divider()
            Button("Pick a date…") { pickingDate = true }
        } label: {
            // A menu can give its label a frame a pixel narrower than the text (seen when
            // the page's add line shows its own menu); tightening fits it in, where it
            // would otherwise be cut to "No due da…".
            Text(dueText)
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
                .allowsTightening(true)
                .multilineTextAlignment(.leading)
        }
    }

    /// "Importance 3": its own, or its area's in grey until it is given one. Picks 0–5, or back to
    /// following the area.
    private var importanceMenu: some View {
        let areaValue = Int(model.tree.importance(model.latest, area).rounded())
        return Menu {
            Picker("Importance", selection: Binding(get: { task.importance ?? -1 }, set: { v in
                Task { await model.changeTask(task.id, in: area) { $0.importance = v < 0 ? nil : v } }
            })) {
                Text("Same as \(area.name) (\(areaValue))").tag(-1)
                ForEach((0...5).reversed(), id: \.self) { Text("\($0)").tag($0) }
            }
        } label: {
            Text("Importance \(task.importance ?? areaValue)")
                .font(Typo.small)
                .foregroundStyle(task.importance == nil ? Palette.mut : Palette.ink)
                .allowsTightening(true)
        }
        .accessibilityLabel("Importance \(task.importance ?? areaValue)" + (task.importance == nil ? ", same as \(area.name)" : ""))
    }

    /// "1 of 3 done" for a task with steps; for a plain one, the way to give it some.
    @ViewBuilder private var stepsNote: some View {
        if let progress = task.progress {
            Text("\(progress) done")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
                .accessibilityLabel("\(progress) steps done")
        } else {
            Button("Break it down") {
                breakingDown = true
            }
            .buttonStyle(.plain)
            .font(Typo.small)
            .foregroundStyle(Palette.mut)
            .accessibilityHint("Adds smaller steps to it")
        }
    }

    /// The smaller steps, under the name, and the line that adds one.
    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(task.steps) { step in
                StepLine(area: area, task: task, step: step)
            }
            HStack(spacing: 2) {
                Image(systemName: "plus")
                    .imageScale(.small)
                    .foregroundStyle(Palette.mut)
                    .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                    .accessibilityHidden(true)
                TextField("Add a smaller step", text: $newStep)
                    .focused($addingStep)
                    .submitLabel(.done)
                    .onSubmit {
                        // Return adds it and stays for the next one; on an empty line it is done.
                        let more = !newStep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        addStep()
                        if more { addingStep = true }
                    }
                    // Straight into the line that "Break it down" brought out.
                    .task { if breakingDown { addingStep = true } }
            }
        }
        .font(Typo.body)
        // The ticks start under the name: their touch area reaches back into the indent.
        .padding(.leading, Metrics.minTouch + 10 - StepLine.tickInset)
    }

    private func commit() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != task.title else { title = task.title; return }
        Task { await model.changeTask(task.id, in: area) { $0.title = t } }
    }

    private func addStep() {
        let t = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
        newStep = ""
        guard !t.isEmpty else { return }
        addedStep = true
        Task { await model.addStep(to: task, in: area, title: t) }
    }

    private func setDue(_ days: Int?) {
        let due = days.flatMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }.map { CalendarDate.string(from: $0) }
        Task { await model.changeTask(task.id, in: area) { $0.due = due } }
    }

    /// "Due Fri, Dec 18", and that a medium- or long-term task has come into its two weeks.
    private var dueText: String {
        guard let label = task.dueLabel else { return "No due date" }
        let ranked = task.term != .short && task.ranks(today: CalendarDate.today())
        return "Due \(label)" + (ranked ? " · ranked now" : "")
    }

    private func setTerm(_ term: TaskTerm) {
        Task { await model.changeTask(task.id, in: area) { $0.term = term } }
    }
}

/// One of a task's smaller steps: a tick, its name (it can be changed until it is done), and a
/// menu to move it or take it out. A step that is done stays, ticked and struck through.
private struct StepLine: View {
    /// How far the tick's glyph sits inside its touch area.
    static let tickInset: CGFloat = 13

    @Environment(AppModel.self) private var model
    let area: Area
    let task: AreaTask
    let step: TaskStep

    @State private var title = ""
    @FocusState private var focused: Bool

    var body: some View {
        let index = task.steps.firstIndex { $0.id == step.id } ?? 0
        HStack(spacing: 2) {
            Button {
                Task { await model.setStep(step, done: !step.done, of: task, in: area) }
            } label: {
                Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
                    .imageScale(.small)
                    .foregroundStyle(step.done ? Palette.up : Palette.mut)
                    .frame(width: Metrics.minTouch, height: Metrics.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(step.done ? "Untick \(step.title)" : "Tick off \(step.title)")

            if step.done {
                Text(step.title)
                    .strikethrough()
                    .foregroundStyle(Palette.mut)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("\(step.title), done")
            } else {
                TextField("Step", text: $title, axis: .vertical)
                    .focused($focused)
                    .submitLabel(.done)
                    .onChange(of: title) { _, t in
                        if t.contains("\n") {
                            title = t.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
                            focused = false
                        }
                    }
            }

            Menu {
                Button { move(by: -1) } label: { Label("Move up", systemImage: "arrow.up") }
                    .disabled(index == 0)
                Button { move(by: 1) } label: { Label("Move down", systemImage: "arrow.down") }
                    .disabled(index >= task.steps.count - 1)
                Divider()
                Button(role: .destructive) {
                    Task { await model.removeStep(step, of: task, in: area) }
                } label: {
                    Label("Remove", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .imageScale(.small)
                    .foregroundStyle(Palette.mut)
                    .frame(width: Metrics.minTouch, height: Metrics.minTouch, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Move or remove \(step.title)")
        }
        .onAppear { title = step.title }
        .onChange(of: step.title) { _, t in title = t }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }

    private func commit() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != step.title else { title = step.title; return }
        Task {
            await model.changeTask(task.id, in: area) { task in
                if let i = task.steps.firstIndex(where: { $0.id == step.id }) { task.steps[i].title = t }
            }
        }
    }

    private func move(by offset: Int) {
        Task { await model.changeTask(task.id, in: area) { $0.moveStep(step.id, by: offset) } }
    }
}

extension AreaTask {
    /// "Fri, Dec 18", or "Jun 1, 2027" in another year; nil with no due date.
    var dueLabel: String? {
        guard let due else { return nil }
        guard let d = CalendarDate.date(from: due) else { return due }
        return Self.dayLabel(d)
    }

    /// The day it was ticked off: "Today", "Yesterday", "Fri, Dec 18", or "Jun 1, 2025" in another
    /// year; nil while it is to do.
    var doneLabel: String? {
        guard let d = doneAt.flatMap(ExportCodec.date(fromTimestamp:)) else { return nil }
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        return Self.dayLabel(d)
    }

    static func dayLabel(_ d: Date) -> String {
        if Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) {
            return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        return d.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

/// A task that has been ticked off, in a done list: the tick puts it back among the ones to do,
/// and the menu can delete it for good.
struct DoneTaskLine: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let task: AreaTask

    var body: some View {
        HStack(spacing: 10) {
            Button {
                Task { await model.reopenTask(task, in: area) }
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Palette.up)
                    .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Put \(task.title) back")

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                if let done = task.doneLabel {
                    Text(done == "Today" || done == "Yesterday" ? "Done \(done.lowercased())" : "Done \(done)")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Menu {
                Button {
                    Task { await model.reopenTask(task, in: area) }
                } label: {
                    Label("Put back", systemImage: "arrow.uturn.backward")
                }
                Divider()
                Button(role: .destructive) {
                    Task { await model.deleteTask(task, in: area) }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .imageScale(.small)
                    .foregroundStyle(Palette.mut)
                    .frame(width: Metrics.minTouch, height: Metrics.minTouch, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Put back or delete \(task.title)")
        }
        .font(Typo.body)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + Metrics.minTouch + 10 }
        .swipeActions {
            Button("Put back") { Task { await model.reopenTask(task, in: area) } }
                .tint(Palette.pet)
            Button("Delete", role: .destructive) { Task { await model.deleteTask(task, in: area) } }
        }
    }
}
