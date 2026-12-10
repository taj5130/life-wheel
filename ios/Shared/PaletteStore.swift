import Observation
import SwiftUI
import UIKit

/// The four colours you can pick yourself (Data › Colours). A pick is kept in the App Group's
/// defaults, so the widget draws with it too, and is used as it is in light and dark mode. With no
/// pick, `Palette` uses its own light and dark defaults.
enum PaletteRole: String, CaseIterable, Identifiable {
    case acc, accSoft, fine, pet
    var id: String { rawValue }

    var title: String {
        switch self {
        case .acc: "Focus now"
        case .accSoft: "Worth working on too"
        case .fine: "Fine"
        case .pet: "Buttons and links"
        }
    }
}

@Observable
final class PaletteStore {
    static let shared = PaletteStore()

    /// Your picks as 0xRRGGBB, by role.
    private(set) var picks: [PaletteRole: UInt32] = [:]

    @ObservationIgnored private let defaults: UserDefaults

    private init() {
        defaults = WidgetSnapshot.appGroup.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        reload()
    }

    /// Reads the picks again (the widget does before each drawing).
    func reload() {
        var found: [PaletteRole: UInt32] = [:]
        for role in PaletteRole.allCases {
            if let n = defaults.object(forKey: key(role)) as? Int { found[role] = UInt32(truncatingIfNeeded: n) }
        }
        if found != picks { picks = found }
    }

    func set(_ role: PaletteRole, _ hex: UInt32) {
        guard picks[role] != hex else { return }
        picks[role] = hex
        defaults.set(Int(hex), forKey: key(role))
    }

    func resetAll() {
        for role in PaletteRole.allCases { defaults.removeObject(forKey: key(role)) }
        picks = [:]
    }

    var hasPicks: Bool { !picks.isEmpty }

    private func key(_ role: PaletteRole) -> String { "palette." + role.rawValue }

    /// 0xRRGGBB of a colour as it shows in the given mode.
    static func hex(of color: Color, dark: Bool = false) -> UInt32 {
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}
