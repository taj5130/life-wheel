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
                    Text(Fading.due(area).map { dueText($0, timed: area.dueMinute != nil) } ?? "Not done yet")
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

/// "Due Tuesday 15 Dec", "Due today", "3 days overdue"; with a time of day, "Due today by 9:00 PM"
/// and "Overdue since 9:00 PM".
private func dueText(_ due: Date, timed: Bool = false) -> String {
    let cal = Calendar.current
    let now = Date()
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: due)).day ?? 0
    let by = timed ? " by " + due.formatted(date: .omitted, time: .shortened) : ""
    if timed, days == 0, due < now { return "Overdue since " + due.formatted(date: .omitted, time: .shortened) }
    switch days {
    case 0: return "Due today" + by
    case 1: return "Due tomorrow" + by
    case 2...6: return "Due " + due.formatted(.dateTime.weekday(.wide)) + by
    case 7...: return "Due " + due.formatted(.dateTime.day().month()) + by
    case -1: return "1 day overdue"
    default: return "\(-days) days overdue"
    }
}

/// "when it's a whole period late", "3 days after it's due".
private func fadeText(_ area: Area) -> String {
    area.fadeDays.map { FadingLength.title($0) + " after it's due" } ?? "when it's a whole period late"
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

extension FadingDetail {
    /// Three notifications, each on or off by itself: before it's due, when it's due, after.
    fileprivate func reminders(_ area: Area) -> some View {
        let r = area.reminders
        func save(_ change: (inout AreaReminders) -> Void) {
            var next = r
            change(&next)
            Task {
                // Ask the first time one is turned on.
                if next.isOn, !r.isOn || notificationsOff { notificationsOff = !(await DueReminders.authorize()) }
                await model.setReminders(area, next)
            }
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Reminders").font(Typo.section).foregroundStyle(Palette.ink)
            Card {
                reminderToggle("Before it's due", isOn: r.before) { on in save { $0.before = on } }
                if r.before {
                    lengthRow("How long before", minutes: r.beforeMinutes) { m in save { $0.beforeMinutes = m } }
                }
                Divider()
                reminderToggle("When it's due", isOn: r.atDue) { on in save { $0.atDue = on } }
                Divider()
                reminderToggle("After it's due", isOn: r.after) { on in save { $0.after = on } }
                if r.after {
                    lengthRow("How long after", minutes: r.afterMinutes) { m in save { $0.afterMinutes = m } }
                }
                if r.isOn, notificationsOff {
                    Divider()
                    Text("Notifications are turned off for Life Wheel, so these can't reach you.")
                        .font(Typo.small)
                        .foregroundStyle(Palette.acc)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(Typo.small.weight(.medium))
                } else if r.isOn, Fading.due(area) == nil {
                    Text("Reminders start once you've tapped Did it for the first time.")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                } else if r.isOn {
                    Text("Tapping Did it moves them to the next due date.")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }
            }
        }
    }

    private func reminderToggle(_ title: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in withAnimation(.easeInOut(duration: 0.2)) { set(on) } })) {
            Text(title).font(Typo.body).foregroundStyle(Palette.ink)
        }
        .tint(Palette.pet)
    }

    private func lengthRow(_ title: String, minutes: Int, set: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(title).font(Typo.body).foregroundStyle(Palette.mut)
            Spacer()
            Picker(title, selection: Binding(get: { DueReminders.nearest(minutes) }, set: set)) {
                ForEach(DueReminders.choices, id: \.self) { m in Text(DueReminders.length(m)).tag(m) }
            }
            .pickerStyle(.menu)
        }
    }
}

/// One fading area: right now, last month, last year, how often to do it, and when you did it.
struct FadingDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let areaId: String
    /// Notifications are turned off for the app in Settings.
    @State private var notificationsOff = false

    var body: some View {
        NavigationStack {
            if let area = model.tree.byId[areaId] {
                content(area)
                    .task { notificationsOff = await DueReminders.denied() }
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
                    HStack {
                        Text("Reaches 0 after").font(Typo.body).foregroundStyle(Palette.ink)
                        Spacer()
                        // 0 stands for "same as the period".
                        Picker("Reaches 0 after", selection: Binding(
                            get: { area.fadeDays.map { FadingLength.nearest($0) } ?? 0 },
                            set: { d in Task { await model.setFadeDays(area, d == 0 ? nil : d) } })) {
                            Text("Same (\(FadingLength.title(area.everyDays)))").tag(0)
                            ForEach(FadingLength.choices, id: \.self) { d in Text(FadingLength.title(Double(d))).tag(d) }
                        }
                        .pickerStyle(.menu)
                    }
                    Divider()
                    Toggle(isOn: Binding(get: { area.dueMinute != nil },
                                         set: { on in Task { await model.setDueMinute(area, on ? 21 * 60 : nil) } })) {
                        Text("By a time of day").font(Typo.body).foregroundStyle(Palette.ink)
                    }
                    .tint(Palette.pet)
                    if let minute = area.dueMinute {
                        DatePicker("Due by", selection: Binding(
                            get: { Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date() },
                            set: { d in
                                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                Task { await model.setDueMinute(area, (c.hour ?? 0) * 60 + (c.minute ?? 0)) }
                            }), displayedComponents: .hourAndMinute)
                            .font(Typo.body)
                            .foregroundStyle(Palette.ink)
                    }
                    if let due = Fading.due(area) {
                        Text(dueText(due, timed: area.dueMinute != nil) + ".")
                            .font(Typo.body.weight(.medium))
                            .foregroundStyle(due < Date() ? Palette.acc : Palette.ink)
                    }
                    Text(area.kind == .practice
                         ? "This is how well you're keeping up, not how good you are: rate that in check-ins, and it's what the wheel shows. Practised that often, it stays at 10. Once it's overdue it fades, and it's at 0 \(fadeText(area))."
                         : area.dueMinute != nil
                         ? "Done that often, it stays at 10 until the time on the day it's due. Then it fades, and it's at 0 \(fadeText(area))."
                         : "Done that often, it stays at 10. Once it's overdue it fades, and it's at 0 \(fadeText(area)).")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }

                Button("Did it") { Task { await model.markDone(area) } }
                    .buttonStyle(PrimaryButtonStyle())

                reminders(area)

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
