import SwiftUI
import UIKit

/// Colour tokens from spec section 6, defined in code (no asset catalog) and following the
/// system light/dark setting.
enum Palette {
    static let bg = dynamic(light: 0xFFFFFF, dark: 0x10121A)
    static let ink = dynamic(light: 0x171A24, dark: 0xE9ECF5)
    static let mut = dynamic(light: 0x5B6174, dark: 0x9CA3B7)
    static let line = dynamic(light: 0xE2E5ED, dark: 0x272B39)
    static let pane = dynamic(light: 0xF4F5F9, dark: 0x171A25)
    /// Buttons, links, sliders, the tab bar.
    static var pet: Color { picked(.pet) ?? defaultPet }
    /// Focus now: wheel fills and focus bars; negative change.
    static var acc: Color { picked(.acc) ?? defaultAcc }
    /// Worth working on too (fills and bars only).
    static var accSoft: Color { picked(.accSoft) ?? defaultAccSoft }
    /// The wheel's fill for an area that is fine (buttons and links keep `pet`).
    static var fine: Color { picked(.fine) ?? defaultFine }

    static let defaultPet = dynamic(light: 0x0C4767, dark: 0x6FA8D2)
    static let defaultAcc = dynamic(light: 0xA10000, dark: 0xEF5B50)
    static let defaultAccSoft = dynamic(light: 0xEC953B, dark: 0xF5AE62)
    static let defaultFine = dynamic(light: 0x126995, dark: 0x3F9BCB)

    static func defaultColor(_ role: PaletteRole) -> Color {
        switch role {
        case .pet: defaultPet
        case .acc: defaultAcc
        case .accSoft: defaultAccSoft
        case .fine: defaultFine
        }
    }

    /// The colour in use for a role: your pick, or the default.
    static func color(_ role: PaletteRole) -> Color {
        switch role {
        case .pet: pet
        case .acc: acc
        case .accSoft: accSoft
        case .fine: fine
        }
    }

    /// A fixed 0xRRGGBB colour, the same in light and dark mode.
    static func color(hex: UInt32) -> Color { Color(uiColor: uiColor(hex)) }

    /// Your pick for a role (Data › Colours), the same in light and dark mode.
    private static func picked(_ role: PaletteRole) -> Color? {
        PaletteStore.shared.picks[role].map { Color(uiColor: uiColor($0)) }
    }
    static let up = dynamic(light: 0x1D7A46, dark: 0x5FD08F)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            uiColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Type steps from spec section 6 (34 big number, 28 screen title, 20 section, 16 body, 13 small),
/// mapped onto system text styles so they scale with Dynamic Type.
enum Typo {
    static let bigNumber = Font.system(.largeTitle).weight(.bold).monospacedDigit()
    static let title = Font.system(.title).weight(.bold)
    static let section = Font.system(.title3).weight(.semibold)
    static let body = Font.system(.callout)
    static let small = Font.system(.footnote)
}

enum Metrics {
    static let cardRadius: CGFloat = 14
    static let buttonRadius: CGFloat = 10
    static let minTouch: CGFloat = 44
}

/// A rounded "pane" card.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}

/// Full-width primary button style (pet background).
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
            .padding(.horizontal, 12)
            .foregroundStyle(Palette.bg)
            .background(Palette.pet.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                        in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
    }
}

/// Full-width secondary button style (outlined).
struct SecondaryButtonStyle: ButtonStyle {
    var foreground: Color = Palette.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: Metrics.minTouch)
            .padding(.horizontal, 12)
            .foregroundStyle(foreground)
            .background(Palette.pane.opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous).stroke(Palette.line))
    }
}
