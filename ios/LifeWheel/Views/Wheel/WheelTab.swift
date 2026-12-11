import LifeWheelCore
import SwiftUI

/// Home: KPIs, level trail, the wheel, where to focus and worth noticing (spec section 4, "Wheel").
struct WheelTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let problem = model.storeProblem {
                        Banner {
                            Text(problem).foregroundStyle(Palette.acc)
                        }
                    }
                    if let error = model.loadError {
                        ErrorBanner(text: error) { Task { await model.reload() } }
                    }
                    if !model.hasLoaded && model.isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    } else if model.hasLoaded && model.tree.areas.isEmpty {
                        NoAreasView()
                    } else if model.hasLoaded {
                        content
                    }
                }
                .padding(16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.bg)
            .navigationTitle("Life Wheel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.showData = true
                    } label: {
                        Image(systemName: "externaldrive")
                            .imageScale(.large)
                            .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
                    }
                    .accessibilityLabel("Data")
                }
            }
            .refreshable { await model.reload() }
        }
    }

    @ViewBuilder
    private var content: some View {
        let c = model.wheelCheckIn
        let prev = model.wheelPrevious
        let scope = model.wheelScope

        if let v = model.viewing {
            Banner {
                Text("Viewing \(CalendarDate.display(v.date))")
                Spacer()
                Button("Back to latest") { model.viewingId = nil }
            }
        } else if model.isPreviewingDraft {
            Banner {
                Text("Previewing your unsaved check-in")
                Spacer()
                Button("Open") { model.tab = .checkIn }
            }
        }

        if model.showsFrame {
            Picker("Time frame", selection: Binding(get: { model.wheelFrame }, set: { f in
                withAnimation(.easeInOut(duration: 0.25)) { model.wheelFrame = f }
            })) {
                ForEach(TimeFrame.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }

        KPIHeader(checkIn: c, previous: prev)

        // Shown at the top level too ("All areas"), so opening an area doesn't push the wheel down.
        LevelTrail(tree: model.tree, scope: scope) { model.wheelScope = $0 }

        WheelView(tree: model.tree, checkIn: c, previous: prev, scope: scope) { id in
            withAnimation(.easeInOut(duration: 0.2)) { model.wheelScope = id }
        }
        .frame(maxWidth: .infinity)

        let zero = model.tree.level(scope).filter { model.tree.importance(c, $0) == 0 }
        if !zero.isEmpty {
            Text("Left off the wheel at importance 0: \(zero.map(\.name).joined(separator: ", ")).")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
        }
        WheelLegend()

        if c == nil {
            Button("Do your first check-in") { model.tab = .checkIn }
                .buttonStyle(PrimaryButtonStyle())
        } else {
            FocusSection(tree: model.tree, checkIn: c, previous: prev, scope: scope) { id in
                withAnimation(.easeInOut(duration: 0.2)) { model.wheelScope = id }
            }
            .id("focus-" + (scope ?? "top"))
            InsightsCard(tree: model.tree, checkIn: c, previous: prev, scope: scope)
                .id("insights-" + (scope ?? "top"))
        }
    }
}

/// Overall score with change, number of check-ins, days since the last one.
struct KPIHeader: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn?
    let previous: CheckIn?

    var body: some View {
        let o = model.tree.overall(checkIn)
        let po = model.tree.overall(previous)
        let change = (o != nil && po != nil) ? Format.change(o! - po!, oneDecimal: true) : nil
        let n = model.checkIns.count
        let days = model.daysSinceLast

        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 24) { kpis(o, change, n, days) }
            VStack(alignment: .leading, spacing: 8) { kpis(o, change, n, days) }
        }
    }

    @ViewBuilder
    private func kpis(_ o: Double?, _ change: String?, _ n: Int, _ days: Int?) -> some View {
        let changeText = change.map { ", change " + $0 } ?? ""
        let daysText = days.map { $0 == 1 ? "1 day" : "\($0) days" } ?? "–"
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.overall(o)).font(Typo.bigNumber).foregroundStyle(Palette.ink)
                if let change {
                    Text(change)
                        .font(Typo.body.weight(.semibold))
                        .foregroundStyle(change.hasPrefix("+") ? Palette.up : Palette.acc)
                }
            }
            Text("weighted score").font(Typo.small).foregroundStyle(Palette.mut)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Weighted score " + Format.overall(o) + changeText)

        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").font(Typo.section).foregroundStyle(Palette.ink)
            Text(n == 1 ? "check-in" : "check-ins").font(Typo.small).foregroundStyle(Palette.mut)
        }
        .accessibilityElement(children: .combine)

        VStack(alignment: .leading, spacing: 2) {
            Text(daysText).font(Typo.section).foregroundStyle(Palette.ink)
            Text("since last check-in").font(Typo.small).foregroundStyle(Palette.mut)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One-line legend: "▬ Width = importance, fill = score   — Previous".
struct WheelLegend: View {
    var body: some View {
        // One line when it fits; stacked at large text sizes.
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { width; previous }
                VStack(alignment: .leading, spacing: 4) { width; previous }
            }
            if PaletteStore.shared.fill == .gradient {
                HStack(spacing: 6) {
                    Text("Score 0")
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(LinearGradient(gradient: WheelPainter.scoreGradient(), startPoint: .leading, endPoint: .trailing))
                        .frame(width: 80, height: 8)
                    Text("10")
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { focusNow; worthToo }
                    VStack(alignment: .leading, spacing: 4) { focusNow; worthToo }
                }
            }
        }
        .font(Typo.small)
        .foregroundStyle(Palette.mut)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PaletteStore.shared.fill == .gradient
            ? "Legend: wedge width is importance, fill is score, the thin line is the previous check-in. Each slice's colour comes from its score on your colour scale, shown from 0 to 10. Tap a sliced wedge to open it."
            : "Legend: wedge width is importance, fill is score, the thin line is the previous check-in. Red is where to focus now, orange is worth working on too, blue is fine. Tap a sliced wedge to open it.")
    }

    private var width: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Palette.fine)
                .frame(width: 16, height: 8)
            Text("Width = importance, fill = score")
        }
    }

    private var focusNow: some View { swatch(Palette.acc, "Focus now") }
    private var worthToo: some View { swatch(Palette.accSoft, "Worth working on too") }

    private func swatch(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 16, height: 8)
            Text(text)
        }
    }

    private var previous: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(Palette.ink.opacity(0.4))
                .frame(width: 16, height: 1.5)
            Text("Previous")
        }
    }
}

/// "All areas › Health & body › Sleep", each part tappable.
struct LevelTrail: View {
    let tree: AreaTree
    let scope: String?
    let onSelect: (String?) -> Void

    var body: some View {
        let path = scope.map { tree.path(to: $0) } ?? []
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if path.isEmpty {
                    Text("All areas").fontWeight(.semibold).foregroundStyle(Palette.ink)
                        .frame(minHeight: Metrics.minTouch)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Button("All areas") { onSelect(nil) }
                        .frame(minHeight: Metrics.minTouch)
                }
                ForEach(Array(path.enumerated()), id: \.element.id) { index, area in
                    Text("›").foregroundStyle(Palette.mut).accessibilityHidden(true)
                    if index == path.count - 1 {
                        Text(area.name).fontWeight(.semibold).foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Button(area.name) { onSelect(area.id) }
                            .frame(minHeight: Metrics.minTouch)
                    }
                }
            }
            .font(Typo.body)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Wheel level")
    }
}

/// A one-line banner with an action, e.g. "Viewing Oct 28, 2026 · Back to latest".
struct Banner<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .font(Typo.body)
            .padding(.horizontal, 14)
            .frame(minHeight: Metrics.minTouch)
            .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
    }
}

struct ErrorBanner: View {
    let text: String
    let retry: () -> Void

    var body: some View {
        Banner {
            Text(text).foregroundStyle(Palette.acc)
            Spacer()
            Button("Retry", action: retry)
        }
    }
}

/// No areas yet: start with the suggested set, or from scratch.
struct NoAreasView: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Start your wheel").font(Typo.section).foregroundStyle(Palette.ink)
            Text("Pick the areas of your life you want to rate. You can rename, nest and remove them any time.")
                .font(Typo.body)
                .foregroundStyle(Palette.mut)
            Button("Start with suggested areas") {
                busy = true
                Task {
                    await model.createStarterAreas()
                    busy = false
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy)
            Button("Start from scratch") { model.tab = .areas }
                .buttonStyle(SecondaryButtonStyle())
            if busy { ProgressView().frame(maxWidth: .infinity) }
        }
        .padding(.top, 24)
    }
}

#Preview {
    WheelTab().environment(AppModel.preview())
}
