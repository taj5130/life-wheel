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
    /// The area choosing which other areas it also shows under.
    @State private var linking: Area?
    /// The area choosing a new parent.
    @State private var moving: Area?

    var body: some View {
        NavigationStack {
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
                        isFirst: isFirst(row.area),
                        isLast: isLast(row.area),
                        linkedFrom: row.isLink ? model.tree.parentOf(row.area) : nil,
                        alsoUnder: row.isLink ? [] : model.tree.linkedParents(of: row.area.id),
                        onToggle: { toggle(row.id) },
                        onRename: { editingId = row.id },
                        onEndRename: { if editingId == row.id { editingId = nil } },
                        onAddSubArea: { addSubArea(to: row) },
                        onLink: { linking = row.area },
                        onMoveTo: { moving = row.area },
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
            .navigationTitle("Areas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { EditButton() }
            .refreshable { await model.reload() }
            .sheet(item: $linking) { area in
                LinkPicker(area: area)
            }
            .sheet(item: $moving) { area in
                MovePicker(area: area) { parentId in
                    if let parentId { expanded.formUnion(model.tree.path(to: parentId).map { a in
                        "/" + model.tree.path(to: a.id).map(\.id).joined(separator: "/")
                    }) }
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
        if area.kind == .fading && subAreaCount == 0 { parts.append("Fades · every \(FadingLength.title(area.everyDays))") }
        if !alsoUnder.isEmpty { parts.append("Also under " + ListFormatter.localizedString(byJoining: alsoUnder.map(\.name))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Score or Fades over time, and how often it needs doing.
    @ViewBuilder
    private var typeMenu: some View {
        Menu {
            Picker("Type", selection: Binding(get: { area.kind }, set: { k in Task { await model.setKind(area, k) } })) {
                Label("Score", systemImage: "slider.horizontal.3").tag(AreaKind.score)
                Label("Fades over time", systemImage: "hourglass").tag(AreaKind.fading)
            }
            if area.kind == .fading {
                Picker("Do it every", selection: Binding(get: { FadingLength.nearest(area.everyDays) },
                                                          set: { d in Task { await model.setKind(area, .fading, everyDays: d) } })) {
                    ForEach(FadingLength.choices, id: \.self) { d in Text(FadingLength.title(Double(d))).tag(d) }
                }
                .pickerStyle(.menu)
            }
        } label: {
            Label(area.kind == .fading ? "Type: Fades over time" : "Type: Score",
                  systemImage: area.kind == .fading ? "hourglass" : "slider.horizontal.3")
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
            Button(action: onAddSubArea) {
                Label("Add sub-area", systemImage: "plus")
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

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(candidates) { row in
                        let on = linked.contains(row.area.id)
                        Button {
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
