import LifeWheelCore
import SwiftUI

/// History: check-ins (newest first) and trends (spec section 4, "History").
struct HistoryTab: View {
    @Environment(AppModel.self) private var model

    private enum Mode: Hashable { case checkIns, trends }
    @State private var mode: Mode = .checkIns

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: $mode) {
                    Text("Check-ins").tag(Mode.checkIns)
                    Text("Trends").tag(Mode.trends)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                switch mode {
                case .checkIns: checkInList
                case .trends: TrendsView()
                }
            }
            .background(Palette.bg)
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                CheckInDetailView(checkInId: id)
            }
        }
    }

    @ViewBuilder
    private var checkInList: some View {
        if model.checkIns.isEmpty {
            ContentUnavailableView {
                Label("No check-ins yet", systemImage: "clock")
            } description: {
                Text("Your check-ins appear here after you save the first one.")
            } actions: {
                Button("Do your first check-in") { model.tab = .checkIn }
            }
            .frame(maxHeight: .infinity)
        } else {
            List {
                ForEach(model.checkIns.reversed()) { c in
                    NavigationLink(value: c.id) {
                        HistoryRow(checkIn: c, overall: model.tree.overall(c))
                    }
                    .listRowBackground(Palette.bg)
                }
            }
            .listStyle(.plain)
            .refreshable { await model.reload() }
        }
    }
}

private struct HistoryRow: View {
    let checkIn: CheckIn
    let overall: Double?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(Format.overall(overall))
                .font(Typo.title.monospacedDigit())
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(CalendarDate.display(checkIn.date))
                    .font(Typo.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                if !checkIn.reflection.isEmpty {
                    Text(checkIn.reflection)
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(CalendarDate.display(checkIn.date)), overall \(Format.overall(overall)). \(checkIn.reflection)")
    }
}

/// One check-in: its wheel, notes and reflection, with Show on wheel, Edit and Delete.
struct CheckInDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let checkInId: String
    @State private var confirmDelete = false

    var body: some View {
        if let c = model.checkIns.first(where: { $0.id == checkInId }) {
            let prev = model.previous(of: c)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KPIRow(overall: model.tree.overall(c), previous: model.tree.overall(prev))
                    WheelView(tree: model.tree, checkIn: c, previous: prev, scope: nil)
                        .frame(maxWidth: .infinity)

                    let notes = model.tree.tops.compactMap { a -> AreaNote? in
                        guard let n = c.items[a.id]?.note, !n.isEmpty else { return nil }
                        return AreaNote(id: a.id, name: a.name, text: n)
                    }
                    if !notes.isEmpty {
                        Card {
                            Text("Notes").font(Typo.section).foregroundStyle(Palette.ink)
                            ForEach(notes) { note in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.name).font(Typo.small.weight(.semibold)).foregroundStyle(Palette.mut)
                                    Text(note.text).font(Typo.body).foregroundStyle(Palette.ink)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    if !c.reflection.isEmpty {
                        Card {
                            Text("Reflection").font(Typo.section).foregroundStyle(Palette.ink)
                            Text(c.reflection).font(Typo.body).foregroundStyle(Palette.ink)
                        }
                    }

                    Button("Show on wheel") { model.showOnWheel(c) }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Edit") { model.startEditing(c) }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Delete", role: .destructive) { confirmDelete = true }
                        .buttonStyle(SecondaryButtonStyle(foreground: Palette.acc))
                }
                .padding(16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.bg)
            .navigationTitle(CalendarDate.display(c.date))
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Delete the check-in from \(CalendarDate.display(c.date))?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    dismiss()
                    Task { await model.deleteCheckIn(c) }
                }
            }
        } else {
            ContentUnavailableView("Check-in not found", systemImage: "questionmark.circle")
        }
    }
}

private struct AreaNote: Identifiable {
    let id: String
    let name: String
    let text: String
}

private struct KPIRow: View {
    let overall: Double?
    let previous: Double?

    var body: some View {
        let change = (overall != nil && previous != nil) ? Format.change(overall! - previous!, oneDecimal: true) : nil
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(Format.overall(overall)).font(Typo.bigNumber).foregroundStyle(Palette.ink)
            if let change {
                Text(change).font(Typo.body.weight(.semibold))
                    .foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
            }
            Text("weighted").font(Typo.small).foregroundStyle(Palette.mut)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    HistoryTab().environment(AppModel.preview(tab: .history))
}
