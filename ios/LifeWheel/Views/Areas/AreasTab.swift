import LifeWheelCore
import SwiftUI

/// The area tree editor (spec section 4, "Areas"): rename inline, add sub-area, move up/down,
/// remove (archive) with confirmation and undo.
struct AreasTab: View {
    @Environment(AppModel.self) private var model
    @State private var pendingRemoval: Area?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Importance is rated at each check-in. Add sub-areas, as deep as you like, to rate an area in more detail; its score becomes their importance-weighted average.")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                        .listRowBackground(Color.clear)
                }

                if model.hasLoaded && model.tree.areas.isEmpty {
                    Section {
                        Button("Start with suggested areas") {
                            Task { await model.createStarterAreas() }
                        }
                    }
                }

                Section {
                    let rows = model.tree.flattened()
                    ForEach(rows) { row in
                        AreaEditRow(
                            area: row.area,
                            depth: row.depth,
                            isFirst: isFirst(row.area),
                            isLast: isLast(row.area),
                            onRemove: { requestRemoval(row.area) }
                        )
                    }
                }

                Section {
                    Button {
                        Task { await model.addArea(parentId: nil) }
                    } label: {
                        Label("Add area", systemImage: "plus.circle.fill")
                            .frame(minHeight: Metrics.minTouch)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Areas")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.reload() }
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

    private func requestRemoval(_ area: Area) {
        if model.tree.hasKids(area.id) {
            pendingRemoval = area
        } else {
            Task { await model.removeArea(area) }
        }
    }
}

private struct AreaEditRow: View {
    @Environment(AppModel.self) private var model
    let area: Area
    let depth: Int
    let isFirst: Bool
    let isLast: Bool
    let onRemove: () -> Void

    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if depth > 0 {
                Rectangle()
                    .fill(Palette.line)
                    .frame(width: 1)
                    .padding(.leading, CGFloat(depth - 1) * 16)
                    .padding(.trailing, 6)
                    .accessibilityHidden(true)
            }
            TextField("Area name", text: $name)
                .font(depth == 0 ? Typo.body.weight(.semibold) : Typo.body)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { focused = false }
                .frame(minHeight: Metrics.minTouch)
                .accessibilityLabel("Name")
                .accessibilityValue(name)
                .accessibilityHint(depth == 0 ? "Top-level area" : "Sub-area, level \(depth + 1)")

            Menu {
                Button {
                    Task { await model.addArea(parentId: area.id) }
                } label: {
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
                Image(systemName: "ellipsis.circle")
                    .imageScale(.large)
                    .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
            }
            .accessibilityLabel("Actions for \(area.name)")
        }
        .fixedSize(horizontal: false, vertical: true)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onRemove) {
                Label("Remove", systemImage: "trash")
            }
        }
        .onAppear { name = area.name }
        .onChange(of: area.name) { _, newValue in
            if !focused { name = newValue }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { commit() }
        }
        .task(id: model.pendingFocusAreaId) {
            guard model.pendingFocusAreaId == area.id else { return }
            // Let the new row settle in the list before focusing it.
            try? await Task.sleep(for: .milliseconds(250))
            focused = true
            model.pendingFocusAreaId = nil
        }
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            name = area.name
            return
        }
        guard trimmed != area.name else { return }
        Task { await model.renameArea(area, to: trimmed) }
    }
}

#Preview {
    AreasTab().environment(AppModel.preview(tab: .areas))
}
