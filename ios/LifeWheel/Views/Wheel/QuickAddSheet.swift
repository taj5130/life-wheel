import LifeWheelCore
import SwiftUI

/// "+" on the Wheel tab: a task for any area, without leaving the wheel. It starts on the area the
/// wheel is opened to, or else the one the last task went to.
struct QuickAddSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The area the wheel is opened to, if any.
    let scope: String?

    @AppStorage("quickAddArea") private var lastAreaId = ""
    @State private var title = ""
    /// The area picked in the sheet; "" until one is, and the task goes to `startingArea`.
    @State private var pickedAreaId = ""
    @State private var term: TaskTerm = .short
    /// Its own importance; nil until it is changed, and the task follows its area's.
    @State private var importance: Int?
    @State private var hasDue = false
    @State private var due = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @FocusState private var titleFocused: Bool

    private var areaId: String { model.tree.byId[pickedAreaId] != nil ? pickedAreaId : startingArea }
    private var area: Area? { model.tree.byId[areaId] }
    private var canAdd: Bool { area != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What needs doing?", text: $title, axis: .vertical)
                        .focused($titleFocused)
                        .submitLabel(.done)
                        // Straight to typing.
                        .task { titleFocused = true }
                        // Return adds it, as the button does.
                        .onChange(of: title) { _, t in
                            if t.contains("\n") {
                                title = t.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
                                add()
                            }
                        }
                }
                Section {
                    NavigationLink {
                        AreaChoiceList(selection: Binding(get: { areaId }, set: { pickedAreaId = $0 }))
                    } label: {
                        LabeledContent("Area") {
                            Text(areaPath)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Stepper(value: Binding(get: { importance ?? areaImportance },
                                           set: { importance = $0 }), in: 0...5) {
                        LabeledContent("Importance") {
                            Text("\(importance ?? areaImportance)")
                                .monospacedDigit()
                                .foregroundStyle(importance == nil ? Palette.mut : Palette.ink)
                        }
                    }
                    .accessibilityValue("\(importance ?? areaImportance)" + (importance == nil ? ", same as \(area?.name ?? "its area")" : ""))
                    Picker("Term", selection: $term) {
                        ForEach(TaskTerm.allCases) { t in Text(t.title).tag(t) }
                    }
                    Toggle("Due date", isOn: $hasDue.animation())
                    if hasDue {
                        DatePicker("Due", selection: $due, displayedComponents: .date)
                    }
                } footer: {
                    Text(note)
                }
            }
            .navigationTitle("New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .fontWeight(.semibold)
                        .disabled(!canAdd)
                }
            }
        }
        .presentationDetents([.large])
    }

    /// The area the wheel is opened to, else where the last one went, else the first area.
    private var startingArea: String {
        let tree = model.tree
        if let scope, tree.byId[scope] != nil { return scope }
        if tree.byId[lastAreaId] != nil { return lastAreaId }
        return tree.tops.first?.id ?? ""
    }

    /// "Health & body › Sleep"
    private var areaPath: String {
        guard area != nil else { return "Choose" }
        return model.tree.path(to: areaId).map(\.name).joined(separator: " › ")
    }

    /// The area's importance now, which a new task starts at.
    private var areaImportance: Int {
        guard let area else { return 0 }
        return Int(model.tree.importance(model.latest, area).rounded())
    }

    /// What will happen to it, in a line.
    private var note: String {
        guard let area else { return "" }
        if term == .short {
            let with = importance == nil
                ? "It ranks in Where to focus with \(area.name)'s importance"
                : "It ranks in Where to focus at importance \(importance!), against how \(area.name) is doing"
            return with + (hasDue ? ", and climbs as its due date gets close." : ".")
        }
        return "It waits under For later, and on \(area.name)'s page, "
            + (hasDue ? "until two weeks before it is due." : "until you make it short term or give it a due date.")
    }

    private func add() {
        guard let area, canAdd else { return }
        let name = title
        let dueDay = hasDue ? CalendarDate.string(from: due) : nil
        Task {
            if await model.addTask(to: area, title: name, due: dueDay, term: term, importance: importance) {
                lastAreaId = area.id
                model.showToast("Added to \(area.name)")
                dismiss()
            }
        }
    }
}

/// Every area, laid out as the tree is, to pick the one a new task goes under.
private struct AreaChoiceList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String

    private struct Row: Identifiable {
        let area: Area
        let depth: Int
        var id: String { area.id }
    }

    var body: some View {
        List(rows) { row in
            Button {
                selection = row.area.id
                dismiss()
            } label: {
                HStack(spacing: 8) {
                    Text(row.area.name)
                        .fontWeight(row.depth == 0 ? .semibold : .regular)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, CGFloat(row.depth) * 18)
                    Spacer(minLength: 8)
                    if row.area.id == selection {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(Palette.pet)
                    }
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(row.area.id == selection ? .isSelected : [])
        }
        .navigationTitle("Area")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The areas depth first, each once: under its own parent, not where it is also shown.
    private var rows: [Row] {
        let tree = model.tree
        var out: [Row] = []
        var seen: Set<String> = []
        func walk(_ area: Area, _ depth: Int) {
            guard seen.insert(area.id).inserted else { return }
            out.append(Row(area: area, depth: depth))
            for kid in tree.kidsOf(area.id) where !tree.isLink(kid.id, under: area.id) {
                walk(kid, depth + 1)
            }
        }
        for top in tree.tops { walk(top, 0) }
        return out
    }
}
