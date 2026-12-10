import Foundation
import LifeWheelCore

/// What the app leaves for its widget: the areas and the last two check-ins, as JSON in the
/// App Group's folder. The widget works everything else out with LifeWheelCore, as the app does.
struct WidgetSnapshot: Codable, Equatable {
    var areas: [Area]
    var latest: CheckIn?
    var previous: CheckIn?
    var checkInCount: Int

    /// "group.<bundle id of the app>", from the `LifeWheelAppGroup` Info.plist key of either target.
    static var appGroup: String? {
        let raw = Bundle.main.object(forInfoDictionaryKey: "LifeWheelAppGroup") as? String
        return (raw?.isEmpty ?? true) ? nil : raw
    }

    static var fileURL: URL? {
        guard let group = appGroup else { return nil }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("widget.json")
    }

    static func read() -> WidgetSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Writes the snapshot; true when it differs from what was there (so the widget needs redrawing).
    @discardableResult
    func write() -> Bool {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return false }
        if let old = try? Data(contentsOf: url), old == data { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
