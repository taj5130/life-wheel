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

    var body: some View {
        NavigationStack {
            List {
                Text("Tap a name to rename. Use ⋯ to add sub-areas, move or remove.")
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
                        isExpanded: expanded.contains(row.area.id),
                        isEditing: editingId == row.area.id,
                        isFirst: isFirst(row.area),
                        isLast: isLast(row.area),
                        onToggle: { toggle(row.area.id) },
                        onRename: { editingId = row.area.id },
                        onEndRename: { if editingId == row.area.id { editingId = nil } },
                        onAddSubArea: { addSubArea(to: row.area) },
                        onRemove: { requestRemoval(row.area) }
                    )
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                }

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
            .refreshable { await model.reload() }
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
            if model.tree.hasKids(row.area.id) && !expanded.contains(row.area.id) {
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

    private func siblings(_ area: Area) -> [Area] {
        model.tree.level(model.tree.parentOf(area)?.id)
    }

    private func isFirst(_ area: Area) -> Bool { siblings(area).first?.id == area.id }
    private func isLast(_ area: Area) -> Bool { siblings(area).last?.id == area.id }

    private func toggle(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    /// Adding a sub-area expands its parent; the new name field then takes focus.
    private func addSubArea(to area: Area) {
        expanded.insert(area.id)
        // Its ancestors too, so the new row is visible.
        var parent = model.tree.parentOf(area)
        while let p = parent {
            expanded.insert(p.id)
            parent = model.tree.parentOf(p)
        }
        Task { await model.addArea(parentId: area.id) }
    }

    /// A newly added area (from `AppModel.addArea`) opens in rename mode.
    private func takePendingFocus(_ id: String?) {
        guard let id else { return }
        editingId = id
        model.pendingFocusAreaId = nil
    }

    private func requestRemoval(_ area: Area) {
        if model.tree.hasKids(area.id) {
            pendingRemoval = area
        } else {
            Task { await model.removeArea(area) }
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
    let onToggle: () -> Void
    let onRename: () -> Void
    let onEndRename: () -> Void
    let onAddSubArea: () -> Void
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
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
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
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(subAreaCount > 0 ? "\(area.name), \(subAreaCount) sub-areas" : area.name)
                .accessibilityHint("Renames it")
            }

            menu
        }
        .frame(minHeight: 48)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onRemove) {
                Label("Remove", systemImage: "trash")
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
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label("Remove", systemImage: "trash")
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

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != area.name else {
            name = area.name
            return
        }
        Task { await model.renameArea(area, to: trimmed) }
    }
}

#Preview {
    AreasTab().environment(AppModel.preview(tab: .areas))
}
