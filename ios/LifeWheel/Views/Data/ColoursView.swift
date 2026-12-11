import SwiftUI
import UIKit
import WidgetKit
import LifeWheelCore

/// What the colour controls are changing: one of your colours, or a point on the By score scale.
private enum Editing: Hashable {
    case role(PaletteRole)
    case stop(UUID)
}

/// Data › Colours: your own wheel at the top, always in full colour, and the controls for one
/// colour at a time under it, so a change shows on the wheel as you make it. (The system colour
/// picker is a sheet that dims and covers what is behind it, which is the thing being judged.)
struct ColoursView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    private var store = PaletteStore.shared

    @State private var editing: Editing = .role(.acc)
    @State private var hue: Double = 0
    @State private var saturation: Double = 0
    @State private var brightness: Double = 0
    @State private var hexText = ""
    @FocusState private var hexFocused: Bool
    /// Earlier states to go back to, newest last, and states undone that Redo brings back.
    @State private var undoStack: [PaletteStore.Snapshot] = []
    @State private var redoStack: [PaletteStore.Snapshot] = []
    /// When the colours last changed: changes close together (one slider drag) are one step.
    @State private var lastChange = Date.distantPast
    /// Set while undo or redo puts a state back, so that it is not recorded as a new change.
    @State private var stepping = false
    /// The colours as they were on arriving here: Cancel (or leaving without Save) puts them back.
    @State private var entry: PaletteStore.Snapshot?
    @State private var saved = false
    @State private var naming = false
    @State private var newSetName = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            WheelView(tree: model.tree, checkIn: model.wheelCheckIn, previous: model.wheelPrevious,
                      scope: nil, showLabels: false)
                .frame(height: 360) // the wheel's radius is half the height less 30
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .background(Palette.bg)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    fillChooser
                    if store.fill == .gradient { scaleEditor }
                    roleChooser
                    sliders
                    hexRow
                    if store.hasPicks {
                        Button("Use the default colours") {
                            store.resetAll()
                            WidgetCenter.shared.reloadAllTimelines()
                            editing = .role(.acc)
                            load()
                        }
                        .font(Typo.body)
                    }
                    savedSetsCard
                    Text("The wheel, the focus list and the widget use these once you tap Save. A colour you pick is used in light and dark mode alike.")
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Palette.pane)
        .navigationTitle("Colours")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(undoStack.isEmpty)
                    .accessibilityLabel("Undo")
                Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(redoStack.isEmpty)
                    .accessibilityLabel("Redo")
                Button("Save") {
                    hexFocused = false
                    saved = true
                    dismiss()
                }
                .fontWeight(.semibold)
                .disabled(entry == store.snapshot)
            }
        }
        .alert("Save these colours", isPresented: $naming) {
            TextField("Name", text: $newSetName)
            Button("Save") {
                let name = newSetName.trimmingCharacters(in: .whitespacesAndNewlines)
                withAnimation { store.saveSet(named: name.isEmpty ? "Set \(store.savedSets.count + 1)" : String(name.prefix(40))) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Give the set a name, to come back to it later.")
        }
        .onChange(of: store.snapshot) { old, _ in record(old) }
        .onAppear {
            if entry == nil { entry = store.snapshot }
            load()
        }
        .onDisappear {
            // Without Save, nothing you tried here stays.
            guard !saved, let entry, entry != store.snapshot else { return }
            store.restore(entry)
            WidgetCenter.shared.reloadAllTimelines()
        }
        .onChange(of: editing) { load() }
        .onChange(of: store.fill) { if store.fill == .solid, case .stop = editing { editing = .role(.acc) } }
    }

    // MARK: Parts

    private var fillChooser: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fill")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
            Picker("Fill", selection: Binding(get: { store.fill }, set: { f in
                withAnimation(.easeInOut(duration: 0.25)) { store.setFill(f) }
                WidgetCenter.shared.reloadAllTimelines()
            })) {
                ForEach(WheelFill.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(store.fill.summary)
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private var roleChooser: some View {
        VStack(spacing: 0) {
            ForEach(PaletteRole.allCases) { r in
                Button { editing = .role(r) } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Palette.color(r))
                            .frame(width: 34, height: 22)
                        Text(r.title)
                            .font(Typo.body)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        if editing == .role(r) {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.pet)
                        }
                    }
                    .frame(minHeight: Metrics.minTouch)
                    .padding(.horizontal, 14)
                    .background(editing == .role(r) ? Palette.pet.opacity(0.08) : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(editing == .role(r) ? .isSelected : [])
                if r != PaletteRole.allCases.last { Divider().padding(.leading, 60) }
            }
        }
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                editingHeader
                Spacer()
            }
            GradientSlider(title: "Hue", value: $hue,
                           colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
                               Color(hue: $0, saturation: max(saturation, 0.6), brightness: max(brightness, 0.8))
                           })
            GradientSlider(title: "Strength", value: $saturation,
                           colors: [Color(hue: hue, saturation: 0, brightness: brightness),
                                    Color(hue: hue, saturation: 1, brightness: brightness)])
            GradientSlider(title: "Brightness", value: $brightness,
                           colors: [.black, Color(hue: hue, saturation: saturation, brightness: 1)])
        }
        .padding(14)
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .onChange(of: hue) { apply() }
        .onChange(of: saturation) { apply() }
        .onChange(of: brightness) { apply() }
    }

    private var hexRow: some View {
        HStack(spacing: 10) {
            Text("Code")
                .font(Typo.body)
                .foregroundStyle(Palette.ink)
            Spacer()
            Text("#").foregroundStyle(Palette.mut)
            TextField("RRGGBB", text: $hexText)
                .font(.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($hexFocused)
                .frame(width: 90)
                .onSubmit { applyHex() }
                .onChange(of: hexFocused) { _, focused in if !focused { applyHex() } }
        }
        .frame(minHeight: Metrics.minTouch)
        .padding(.horizontal, 14)
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    // MARK: Scale

    private var scaleEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Scale")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                Spacer()
                if store.customScale != nil {
                    Button("Reset scale") {
                        withAnimation(.easeInOut(duration: 0.25)) { store.resetScale() }
                        editing = .stop(store.scale[0].id)
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    .font(Typo.small)
                }
            }
            ScaleBar(stops: store.scale, selected: selectedStop?.id,
                     onSelect: { editing = .stop($0) },
                     onMove: { id, score in move(id, to: score) },
                     onEnd: { WidgetCenter.shared.reloadAllTimelines() })
            HStack {
                Button { addPoint() } label: {
                    Label("Add a point", systemImage: "plus.circle.fill")
                }
                .disabled(store.scale.count >= ScaleStop.most)
                Spacer()
                Button(role: .destructive) { removePoint() } label: {
                    Label("Remove point", systemImage: "minus.circle")
                }
                .disabled(selectedStop == nil || store.scale.count <= 2)
            }
            .font(Typo.body)
            .frame(minHeight: Metrics.minTouch)
        }
        .padding(14)
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    /// What the sliders change, and for a scale point that uses one of your colours, a way to give
    /// it its own.
    private var editingHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            switch editing {
            case .role(let r):
                Text(r.title)
            case .stop:
                if let stop = selectedStop {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Point at \(Format.score(stop.score))")
                        if let r = stop.role {
                            Text("Uses your \(r.title) colour, so changing it changes that colour too.")
                                .foregroundStyle(Palette.mut)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    if stop.role != nil {
                        Button("Own colour") { unlink() }
                    }
                }
            }
        }
        .font(Typo.small)
        .foregroundStyle(Palette.ink)
    }

    private var selectedStop: ScaleStop? {
        guard case .stop(let id) = editing else { return nil }
        return store.scale.first { $0.id == id }
    }

    /// Changes the scale, turning the default into your own first.
    private func editScale(_ change: (inout [ScaleStop]) -> Void) {
        var stops = store.scale
        change(&stops)
        store.setScale(stops)
    }

    private func move(_ id: UUID, to score: Double) {
        editing = .stop(id)
        editScale { stops in
            if let i = stops.firstIndex(where: { $0.id == id }) { stops[i].score = score }
        }
    }

    /// Adds a point in the middle of the widest gap, in the colour the scale has there now.
    private func addPoint() {
        let scores = [0.0] + store.scale.map(\.score) + [10.0]
        var best = (gap: -1.0, at: 5.0)
        for (a, b) in zip(scores, scores.dropFirst()) where b - a > best.gap {
            best = (b - a, (a + b) / 2)
        }
        let at = (best.at * 10).rounded() / 10
        let hex = PaletteStore.hex(of: WheelPainter.scoreColor(at), dark: scheme == .dark)
        let stop = ScaleStop(score: at, hex: hex)
        withAnimation(.easeInOut(duration: 0.2)) { editScale { $0.append(stop) } }
        editing = .stop(stop.id)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func removePoint() {
        guard let stop = selectedStop, store.scale.count > 2 else { return }
        let i = store.scale.firstIndex(of: stop) ?? 0
        withAnimation(.easeInOut(duration: 0.2)) { editScale { $0.removeAll { $0.id == stop.id } } }
        editing = .stop(store.scale[min(i, store.scale.count - 1)].id)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Gives a point that uses one of your colours a colour of its own, starting from the same one.
    private func unlink() {
        guard let stop = selectedStop, stop.role != nil else { return }
        let hex = PaletteStore.hex(of: WheelPainter.color(of: stop), dark: scheme == .dark)
        editScale { stops in
            if let i = stops.firstIndex(where: { $0.id == stop.id }) { stops[i].role = nil; stops[i].hex = hex }
        }
    }

    // MARK: State

    private var currentColor: Color {
        switch editing {
        case .role(let r): Palette.color(r)
        case .stop: selectedStop.map(WheelPainter.color(of:)) ?? Palette.acc
        }
    }

    // MARK: Saved sets

    private var savedSetsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Saved sets")
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
            ForEach(store.savedSets) { set in
                Button { use(set) } label: {
                    HStack(spacing: 12) {
                        HStack(spacing: 3) {
                            ForEach([PaletteRole.acc, .accSoft, .fine, .pet]) { r in
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(set.colours.picks[r].map(Palette.color(hex:)) ?? Palette.defaultColor(r))
                                    .frame(width: 16, height: 22)
                            }
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(set.name)
                                .font(Typo.body)
                                .foregroundStyle(Palette.ink)
                            if set.colours.fill == .gradient {
                                Text("By score")
                                    .font(Typo.small)
                                    .foregroundStyle(Palette.mut)
                            }
                        }
                        Spacer()
                        if set.colours == store.snapshot {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.pet)
                        }
                    }
                    .frame(minHeight: Metrics.minTouch)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        if let i = store.savedSets.firstIndex(of: set) {
                            withAnimation { store.deleteSets(at: [i]) }
                        }
                    } label: {
                        Label("Delete \(set.name)", systemImage: "trash")
                    }
                }
                .accessibilityHint("Uses these colours. Touch and hold to delete.")
                Divider().padding(.leading, 14)
            }
            Button {
                newSetName = ""
                naming = true
            } label: {
                Label("Save these colours as a set…", systemImage: "plus.circle.fill")
                    .font(Typo.body)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTouch, alignment: .leading)
            }
            .padding(.horizontal, 14)
            if !store.savedSets.isEmpty {
                Text("Touch and hold a set to delete it.")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            }
        }
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    /// Loads a saved set (an ordinary change: Undo takes it back, Save keeps it).
    private func use(_ set: PaletteStore.SavedSet) {
        hexFocused = false
        withAnimation(.easeInOut(duration: 0.25)) { store.restore(set.colours) }
        lastChange = .distantPast
        settleEditing()
        load()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func settleEditing() {
        if case .stop = editing, selectedStop == nil { editing = store.fill == .gradient ? .stop(store.scale[0].id) : .role(.acc) }
        if store.fill == .solid, case .stop = editing { editing = .role(.acc) }
    }

    // MARK: Undo

    private func record(_ old: PaletteStore.Snapshot) {
        if stepping {
            stepping = false
            return
        }
        let now = Date()
        if undoStack.isEmpty || now.timeIntervalSince(lastChange) > 0.8 { undoStack.append(old) }
        lastChange = now
        redoStack.removeAll()
    }

    private func undo() {
        guard let s = undoStack.popLast() else { return }
        redoStack.append(store.snapshot)
        step(to: s)
    }

    private func redo() {
        guard let s = redoStack.popLast() else { return }
        undoStack.append(store.snapshot)
        step(to: s)
    }

    private func step(to s: PaletteStore.Snapshot) {
        hexFocused = false
        if s != store.snapshot { stepping = true }
        withAnimation(.easeInOut(duration: 0.25)) { store.restore(s) }
        // Each step is its own, however soon the next change comes.
        lastChange = .distantPast
        settleEditing()
        load()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Reads the colour being edited into the sliders.
    private func load() {
        let hex = PaletteStore.hex(of: currentColor, dark: scheme == .dark)
        let ui = UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                         blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        loading = true
        hue = h; saturation = s; brightness = b
        hexText = String(format: "%06X", hex)
        DispatchQueue.main.async { loading = false }
    }

    @State private var loading = false

    /// Writes a colour to what is being edited: one of your colours, or a scale point (a point that
    /// uses one of your colours changes that colour).
    private func write(_ hex: UInt32) {
        switch editing {
        case .role(let r):
            store.set(r, hex)
        case .stop(let id):
            guard let stop = selectedStop else { return }
            if let r = stop.role {
                store.set(r, hex)
            } else {
                editScale { stops in
                    if let i = stops.firstIndex(where: { $0.id == id }) { stops[i].hex = hex }
                }
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func apply() {
        guard !loading else { return }
        let ui = UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        let hex = byte(r) << 16 | byte(g) << 8 | byte(b)
        write(hex)
        if !hexFocused { hexText = String(format: "%06X", hex) }
    }

    private func applyHex() {
        let digits = hexText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard digits.count == 6, let hex = UInt32(digits, radix: 16) else {
            load()
            return
        }
        write(hex)
        load()
    }
}

/// The By score scale: a 0–10 gradient bar with a round handle for each point. Tap a handle to
/// choose it, drag it to move it.
private struct ScaleBar: View {
    let stops: [ScaleStop]
    let selected: UUID?
    let onSelect: (UUID) -> Void
    let onMove: (UUID, Double) -> Void
    let onEnd: () -> Void

    private let handle: CGFloat = 28

    @ViewBuilder
    private func pointView(_ stop: ScaleStop, inset: CGFloat, span: CGFloat) -> some View {
        let on = stop.id == selected
        let x = inset + span * CGFloat(stop.score / 10)
        if on {
            Text(Format.score(stop.score))
                .font(Typo.small.weight(.semibold).monospacedDigit())
                .foregroundStyle(Palette.ink)
                .fixedSize()
                .frame(width: 60)
                .position(x: x, y: 11)
        }
        knob(stop, on: on)
            .position(x: x, y: 30 + handle / 2)
            .gesture(drag(stop, inset: inset, span: span))
            .accessibilityElement()
            .accessibilityLabel("Point at \(Format.score(stop.score))")
            .accessibilityValue(stop.role.map { "Uses your \($0.title) colour" } ?? "Own colour")
            .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            .accessibilityAction { onSelect(stop.id) }
            .accessibilityAdjustableAction { dir in
                let step = dir == .increment ? 0.5 : -0.5
                onMove(stop.id, min(10, max(0, stop.score + step)))
                onEnd()
            }
    }

    private func knob(_ stop: ScaleStop, on: Bool) -> some View {
        let ring: Color = on ? Palette.pet : Palette.line
        return Circle()
            .fill(WheelPainter.color(of: stop))
            .overlay(Circle().stroke(Color.white, lineWidth: 3))
            .overlay(Circle().stroke(ring, lineWidth: on ? 2.5 : 1).padding(on ? -3 : -0.5))
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .frame(width: handle, height: handle)
            .scaleEffect(on ? 1.12 : 1)
    }

    private func drag(_ stop: ScaleStop, inset: CGFloat, span: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("scale"))
            .onChanged { g in
                if g.translation == .zero { onSelect(stop.id); return }
                let v = min(10, max(0, Double((g.location.x - inset) / span) * 10))
                onMove(stop.id, (v * 10).rounded() / 10)
            }
            .onEnded { _ in onEnd() }
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let inset = handle / 2, span = max(1, geo.size.width - handle)
                ZStack(alignment: .topLeading) {
                    Capsule()
                        .fill(LinearGradient(gradient: WheelPainter.scoreGradient(stops),
                                             startPoint: .leading, endPoint: .trailing))
                        .overlay(Capsule().stroke(Palette.line))
                        .frame(width: span, height: 16)
                        .offset(x: inset, y: 30 + (handle - 16) / 2)
                    ForEach(stops) { stop in
                        pointView(stop, inset: inset, span: span)
                    }
                }
                .coordinateSpace(name: "scale")
                .animation(.easeOut(duration: 0.12), value: selected)
            }
            .frame(height: 30 + handle)
            HStack {
                Text("0")
                Spacer()
                Text("5")
                Spacer()
                Text("10")
            }
            .font(Typo.small.monospacedDigit())
            .foregroundStyle(Palette.mut)
            .padding(.horizontal, handle / 2 - 4)
        }
    }
}

/// A slider drawn as a gradient bar with a round knob.
private struct GradientSlider: View {
    let title: String
    @Binding var value: Double
    let colors: [Color]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Typo.small)
                .foregroundStyle(Palette.mut)
            GeometryReader { geo in
                let w = geo.size.width, knob: CGFloat = 44
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 28)
                        .overlay(Capsule().stroke(Palette.line))
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .frame(width: knob, height: knob)
                        .offset(x: (w - knob) * value)
                }
                .frame(height: knob)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    value = min(1, max(0, (g.location.x - knob / 2) / max(1, w - knob)))
                })
            }
            .frame(height: 44)
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(1, value + 0.05)
            case .decrement: value = max(0, value - 0.05)
            @unknown default: break
            }
        }
    }
}
