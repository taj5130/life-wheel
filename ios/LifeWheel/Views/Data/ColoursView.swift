import SwiftUI
import UIKit
import WidgetKit

/// Data › Colours: your own wheel at the top, always in full colour, and the controls for one
/// colour at a time under it, so a change shows on the wheel as you make it. (The system colour
/// picker is a sheet that dims and covers what is behind it, which is the thing being judged.)
struct ColoursView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    private var store = PaletteStore.shared

    @State private var role: PaletteRole = .acc
    @State private var hue: Double = 0
    @State private var saturation: Double = 0
    @State private var brightness: Double = 0
    @State private var hexText = ""
    @FocusState private var hexFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            WheelView(tree: model.tree, checkIn: model.wheelCheckIn, previous: model.wheelPrevious,
                      scope: nil, showLabels: false)
                .frame(height: 270) // the wheel's radius is half the height less 30
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .background(Palette.bg)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    roleChooser
                    sliders
                    hexRow
                    if store.hasPicks {
                        Button("Use the default colours") {
                            store.resetAll()
                            WidgetCenter.shared.reloadAllTimelines()
                            load(role)
                        }
                        .font(Typo.body)
                    }
                    Text("The wheel, the focus list and the widget use these. A colour you pick is used in light and dark mode alike.")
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
        .onAppear { load(role) }
        .onChange(of: role) { _, new in load(new) }
    }

    // MARK: Parts

    private var roleChooser: some View {
        VStack(spacing: 0) {
            ForEach(PaletteRole.allCases) { r in
                Button { role = r } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(color(r))
                            .frame(width: 34, height: 22)
                        Text(r.title)
                            .font(Typo.body)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        if r == role {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.pet)
                        }
                    }
                    .frame(minHeight: Metrics.minTouch)
                    .padding(.horizontal, 14)
                    .background(r == role ? Palette.pet.opacity(0.08) : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(r == role ? .isSelected : [])
                if r != PaletteRole.allCases.last { Divider().padding(.leading, 60) }
            }
        }
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 14) {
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

    // MARK: State

    private func color(_ r: PaletteRole) -> Color {
        switch r {
        case .acc: Palette.acc
        case .accSoft: Palette.accSoft
        case .fine: Palette.fine
        case .pet: Palette.pet
        }
    }

    /// Reads the role's present colour into the sliders.
    private func load(_ r: PaletteRole) {
        let hex = PaletteStore.hex(of: color(r), dark: scheme == .dark)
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

    private func apply() {
        guard !loading else { return }
        let ui = UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        let hex = byte(r) << 16 | byte(g) << 8 | byte(b)
        store.set(role, hex)
        if !hexFocused { hexText = String(format: "%06X", hex) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func applyHex() {
        let digits = hexText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard digits.count == 6, let hex = UInt32(digits, radix: 16) else {
            load(role)
            return
        }
        store.set(role, hex)
        WidgetCenter.shared.reloadAllTimelines()
        load(role)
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
                let w = geo.size.width, knob: CGFloat = 28
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 14)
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
            .frame(height: 28)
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
