import LifeWheelCore
import SwiftUI

/// On a fading area's row in the focus list: when it is due, and "Did it". Tapping the due line
/// opens the area's month, year and history.
struct FadingLine: View {
    @Environment(AppModel.self) private var model
    let area: Area
    @State private var showDetail = false

    var body: some View {
        HStack(spacing: 8) {
            Button { showDetail = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "hourglass")
                    Text(Fading.due(area).map(dueText) ?? "Not done yet")
                }
                .font(Typo.small.weight(.medium))
                .foregroundStyle(Fading.due(area).map { $0 < Date() } == true ? Palette.acc : Palette.mut)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the last month and year")

            Spacer(minLength: 4)

            Button { Task { await model.markDone(area) } } label: {
                Label("Did it", systemImage: "checkmark")
                    .font(Typo.small.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(Palette.pet)
            .accessibilityLabel("Did \(area.name)")
        }
        .sheet(isPresented: $showDetail) {
            FadingDetail(areaId: area.id)
        }
    }
}

/// On a practice area's row: the two halves of its score.
struct PracticeLine: View {
    let skill: Double?
    let keep: Double?

    var body: some View {
        HStack(spacing: 14) {
            part("Skill", skill)
            part("Keeping up", keep)
        }
        .accessibilityElement(children: .combine)
    }

    private func part(_ title: String, _ v: Double?) -> some View {
        HStack(spacing: 6) {
            Text(title).font(Typo.small).foregroundStyle(Palette.mut)
            Text(v.map { Format.score($0) } ?? "–")
                .font(Typo.small.weight(.semibold).monospacedDigit())
                .foregroundStyle(Palette.ink)
            FadingBar(value: v).frame(width: 44)
        }
    }
}

/// "Due Tuesday 15 Dec", "Due today", "3 days overdue".
private func dueText(_ due: Date) -> String {
    let cal = Calendar.current
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: due)).day ?? 0
    switch days {
    case 0: return "Due today"
    case 1: return "Due tomorrow"
    case 2...6: return "Due " + due.formatted(.dateTime.weekday(.wide))
    case 7...: return "Due " + due.formatted(.dateTime.day().month())
    case -1: return "1 day overdue"
    default: return "\(-days) days overdue"
    }
}

/// The colour for a 0–10 value: blue when fine, orange worth doing, red needs doing.
private func fadingColor(_ v: Double?) -> Color {
    guard let v else { return Palette.line }
    return v >= 8 ? Palette.fine : v >= 5 ? Palette.accSoft : Palette.acc
}

private struct FadingBar: View {
    let value: Double?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule().fill(fadingColor(value))
                    .frame(width: max(0, g.size.width * (value ?? 0) / 10))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// One fading area: right now, last month, last year, how often to do it, and when you did it.
struct FadingDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let areaId: String

    var body: some View {
        NavigationStack {
            if let area = model.tree.byId[areaId] {
                content(area)
                    .navigationTitle(area.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
            }
        }
        .presentationDetents([.large])
    }

    private func content(_ area: Area) -> some View {
        let now = Fading.now(area)
        let keeping = area.kind == .practice
        let month = Fading.average(area, overDays: 30)
        let year = Fading.average(area, overDays: 365)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if keeping {
                    Text("Keeping up").font(Typo.section).foregroundStyle(Palette.ink)
                }
                HStack(spacing: 10) {
                    tile("Right now", now)
                    tile("Last month", month)
                    tile("Last year", year)
                }

                Card {
                    HStack {
                        Text(area.kind == .practice ? "Practise every" : "Do it every").font(Typo.body).foregroundStyle(Palette.ink)
                        Spacer()
                        Picker("Do it every", selection: Binding(get: { FadingLength.nearest(area.everyDays) },
                                                                  set: { d in Task { await model.setKind(area, area.kind, everyDays: d) } })) {
                            ForEach(FadingLength.choices, id: \.self) { d in Text(FadingLength.title(Double(d))).tag(d) }
                        }
                        .pickerStyle(.menu)
                    }
                    if let due = Fading.due(area) {
                        Text(dueText(due) + ".")
                            .font(Typo.body.weight(.medium))
                            .foregroundStyle(due < Date() ? Palette.acc : Palette.ink)
                    }
                    Text(area.kind == .practice
                         ? "This is how well you're keeping up, not how good you are: rate that in check-ins, and it's what the wheel shows. Practised that often, it stays at 10. Once it's overdue it fades, and it's at 0 when it's a whole period late."
                         : "Done that often, it stays at 10. Once it's overdue it fades, and it's at 0 when it's a whole period late.")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }

                Button("Did it") { Task { await model.markDone(area) } }
                    .buttonStyle(PrimaryButtonStyle())

                if !area.doneAt.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Done").font(Typo.section).foregroundStyle(Palette.ink)
                        ForEach(area.doneAt.sorted(by: >).prefix(12), id: \.self) { d in
                            Text(d.formatted(date: .abbreviated, time: .shortened))
                                .font(Typo.body)
                                .foregroundStyle(Palette.ink)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Palette.bg)
    }

    private func tile(_ title: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Typo.small).foregroundStyle(Palette.mut)
            Text(v.map { Format.score($0) } ?? "–")
                .font(Typo.title.monospacedDigit())
                .foregroundStyle(Palette.ink)
            FadingBar(value: v)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
