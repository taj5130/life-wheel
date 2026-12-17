import Observation
import SwiftUI
import UIKit

/// The four colours you can pick yourself (Data › Colours). A pick is kept in the App Group's
/// defaults, so the widget draws with it too, and is used as it is in light and dark mode. With no
/// pick, `Palette` uses its own light and dark defaults.
enum PaletteRole: String, CaseIterable, Identifiable, Codable {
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

/// How the wheel fills its slices (Data › Colours › Fill).
enum WheelFill: String, CaseIterable, Identifiable, Codable {
    /// One of the three colours: focus now, worth working on too, fine.
    case solid
    /// One colour per slice, picked by its score from your colour scale (`PaletteStore.scale`).
    case gradient
    var id: String { rawValue }

    var title: String {
        switch self {
        case .solid: "Solid"
        case .gradient: "By score"
        }
    }

    var summary: String {
        switch self {
        case .solid: "Red is where to focus now, orange is worth working on too, blue is fine."
        case .gradient: "Each slice's colour comes from its score on the scale below. Drag a point to move it, or tap it to change its colour."
        }
    }
}

/// What a slice's colour says when the fill is By score (the switch under the wheel).
enum WheelColouring: String, CaseIterable, Identifiable {
    /// Its score on your colour scale.
    case score
    /// Its focus priority, coloured like its bar in "Where to focus".
    case priority
    var id: String { rawValue }

    var title: String {
        switch self {
        case .score: "Score"
        case .priority: "Priority"
        }
    }
}

/// One point on the By score colour scale: a score from 0 to 10 and its colour. A point can use
/// one of your wheel colours, so changing that colour changes the scale too, or a colour of its own.
struct ScaleStop: Codable, Equatable, Identifiable {
    var id = UUID()
    var score: Double
    /// Set when the point uses a wheel colour.
    var role: PaletteRole?
    /// 0xRRGGBB when the point has a colour of its own.
    var hex: UInt32?

    /// Your three wheel colours: Focus now at 0, Worth working on too at 2, Fine at 10.
    static let defaults: [ScaleStop] = [
        ScaleStop(score: 0, role: .acc), ScaleStop(score: 2, role: .accSoft), ScaleStop(score: 10, role: .fine),
    ]
    static let most = 8
}

@Observable
final class PaletteStore {
    static let shared = PaletteStore()

    /// Your picks as 0xRRGGBB, by role.
    private(set) var picks: [PaletteRole: UInt32] = [:]
    /// How the wheel fills its slices.
    private(set) var fill: WheelFill = .solid
    /// What a slice's colour says when the fill is By score.
    private(set) var colouring: WheelColouring = .score
    /// What a slice's length (how far it reaches out) says: its score, or its focus priority.
    private(set) var length: WheelColouring = .score
    /// The By score colour scale, sorted by score; `nil` until you change it from the default.
    private(set) var customScale: [ScaleStop]?
    /// The By score colour scale in use, sorted by score.
    var scale: [ScaleStop] { customScale ?? ScaleStop.defaults }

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
        let f = defaults.string(forKey: Self.fillKey).flatMap(WheelFill.init(rawValue:)) ?? .solid
        if f != fill { fill = f }
        let by = defaults.string(forKey: Self.colouringKey).flatMap(WheelColouring.init(rawValue:)) ?? .score
        if by != colouring { colouring = by }
        let len = defaults.string(forKey: Self.lengthKey).flatMap(WheelColouring.init(rawValue:)) ?? .score
        if len != length { length = len }
        let s = defaults.data(forKey: Self.scaleKey).flatMap { try? JSONDecoder().decode([ScaleStop].self, from: $0) }
        if s != customScale { customScale = s.flatMap { $0.count >= 2 ? $0 : nil } }
        let sets = defaults.data(forKey: Self.setsKey).flatMap { try? JSONDecoder().decode([SavedSet].self, from: $0) } ?? []
        if sets != savedSets { savedSets = sets }
    }

    /// Replaces the colour scale. Keeps it sorted; fewer than two points is ignored.
    func setScale(_ stops: [ScaleStop]) {
        guard stops.count >= 2 else { return }
        let sorted = stops.sorted { $0.score < $1.score }
        guard sorted != scale else { return }
        customScale = sorted
        if let data = try? JSONEncoder().encode(sorted) { defaults.set(data, forKey: Self.scaleKey) }
    }

    func resetScale() {
        customScale = nil
        defaults.removeObject(forKey: Self.scaleKey)
    }

    private static let scaleKey = "palette.scale"

    func setFill(_ f: WheelFill) {
        guard f != fill else { return }
        fill = f
        defaults.set(f.rawValue, forKey: Self.fillKey)
    }

    private static let fillKey = "palette.fill"

    func setColouring(_ c: WheelColouring) {
        guard c != colouring else { return }
        colouring = c
        defaults.set(c.rawValue, forKey: Self.colouringKey)
    }

    private static let colouringKey = "palette.colouring"

    func setLength(_ l: WheelColouring) {
        guard l != length else { return }
        length = l
        defaults.set(l.rawValue, forKey: Self.lengthKey)
    }

    private static let lengthKey = "palette.length"

    func set(_ role: PaletteRole, _ hex: UInt32) {
        guard picks[role] != hex else { return }
        picks[role] = hex
        defaults.set(Int(hex), forKey: key(role))
    }

    func resetAll() {
        for role in PaletteRole.allCases { defaults.removeObject(forKey: key(role)) }
        defaults.removeObject(forKey: Self.fillKey)
        defaults.removeObject(forKey: Self.scaleKey)
        picks = [:]
        fill = .solid
        customScale = nil
    }

    var hasPicks: Bool { !picks.isEmpty || fill != .solid || customScale != nil }

    /// Everything you can change, as one value: what undo and redo step between.
    struct Snapshot: Equatable, Codable {
        var picks: [PaletteRole: UInt32]
        var fill: WheelFill
        var customScale: [ScaleStop]?
    }

    /// A set of colours you saved under a name, to come back to.
    struct SavedSet: Identifiable, Equatable, Codable {
        var id = UUID()
        var name: String
        var colours: Snapshot
    }

    /// Your saved sets, oldest first. Saved as soon as you add or delete one.
    private(set) var savedSets: [SavedSet] = []
    private static let setsKey = "palette.savedSets"

    func saveSet(named name: String) {
        savedSets.append(SavedSet(name: name, colours: snapshot))
        storeSets()
    }

    func deleteSets(at offsets: IndexSet) {
        savedSets.remove(atOffsets: offsets)
        storeSets()
    }

    private func storeSets() {
        if let data = try? JSONEncoder().encode(savedSets) { defaults.set(data, forKey: Self.setsKey) }
    }

    var snapshot: Snapshot { Snapshot(picks: picks, fill: fill, customScale: customScale) }

    /// Puts back an earlier `snapshot`, stored as well.
    func restore(_ s: Snapshot) {
        for role in PaletteRole.allCases {
            if let hex = s.picks[role] { defaults.set(Int(hex), forKey: key(role)) } else { defaults.removeObject(forKey: key(role)) }
        }
        defaults.set(s.fill.rawValue, forKey: Self.fillKey)
        if let scale = s.customScale, let data = try? JSONEncoder().encode(scale) {
            defaults.set(data, forKey: Self.scaleKey)
        } else {
            defaults.removeObject(forKey: Self.scaleKey)
        }
        picks = s.picks
        fill = s.fill
        customScale = s.customScale
    }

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
