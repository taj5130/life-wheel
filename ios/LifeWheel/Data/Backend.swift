import Foundation
import LifeWheelCore

struct LoadedData: Sendable {
    /// All areas, including archived ones (the tree filters them).
    var areas: [Area]
    var checkIns: [CheckIn]
}

/// Where the data lives, for the Data screen.
enum StorageKind: Equatable, Sendable {
    /// In memory only (demo mode and previews).
    case demo
    /// On this device only.
    case device
    /// On this device and synced with the person's iCloud (CloudKit private database).
    case iCloud
}

/// The stored data and its operations (spec section 2). Each call is atomic.
/// Implemented by `LocalBackend` (SwiftData) and `DemoBackend` (in memory).
protocol Backend: AnyObject, Sendable {
    var storage: StorageKind { get }

    func loadAll() async throws -> LoadedData
    /// Saves a new check-in (`id == nil`) or replaces the date, reflection and items of an existing
    /// one, keeping its id and createdAt. Returns its id.
    func saveCheckIn(id: String?, date: String, reflection: String, items: [SaveItem]) async throws -> String
    /// Deletes a check-in and returns the record as it was, for undo (nil if it did not exist).
    func deleteCheckIn(id: String) async throws -> ExportCheckIn?
    /// Undo of a delete: puts the same record back (same id, createdAt and items).
    func restoreCheckIn(_ record: ExportCheckIn) async throws
    func addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int) async throws -> Area
    func renameArea(id: String, name: String) async throws
    func setSortOrder(id: String, sortOrder: Int) async throws
    /// Whether the area is rated or fades, and how many days it lasts.
    func setKind(id: String, kind: AreaKind, everyDays: Int) async throws
    /// The times "Did it" was tapped for a fading area (ISO 8601).
    func setDoneAt(id: String, doneAt: [String]) async throws
    /// The time of day a fading area is due by, in minutes after midnight; nil for none.
    func setDueMinute(id: String, minute: Int?) async throws
    /// How many days after it is due a fading area takes to reach 0; nil for its period.
    func setFadeDays(id: String, days: Int?) async throws
    /// Which notifications a fading or practice area sends around its due date.
    func setReminders(id: String, reminders: AreaReminders) async throws
    /// What a 10 looks like for the area, in the person's words ("" for none).
    func setTen(id: String, text: String) async throws
    /// The area's one-off tasks, replaced as a whole.
    func setTasks(id: String, tasks: [AreaTask]) async throws
    /// Moves an area (with everything under it) to another parent, or to the top level (nil).
    func setParent(id: String, parentId: String?) async throws
    /// The other areas an area also shows under (`Area.alsoUnder`).
    func setAlsoUnder(id: String, parentIds: [String]) async throws
    /// Archives the area and its whole subtree; returns the ids it archived (those not archived already).
    func archiveArea(id: String) async throws -> [String]
    /// Undo of `archiveArea`: clears `archivedAt` on exactly these areas.
    func unarchiveAreas(ids: [String]) async throws
    /// Every stored record, archived areas included (spec section 2.1).
    func exportAll() async throws -> ExportFile
    /// Replaces all stored data with the file's records in one transaction.
    func replaceAll(with file: ExportFile) async throws
    /// Deletes every area and check-in.
    func eraseAll() async throws
}

enum BackendError: Error {
    case notFound
}

/// Shared helpers for the backends.
enum Records {
    /// The current time as an export timestamp ("2026-12-09T18:30:00Z").
    static func now() -> String { ExportCodec.timestamp(Date()) }

    /// A new record id (UUID string, as in the export file).
    static func newId() -> String { UUID().uuidString.lowercased() }

    /// The items of a save: notes trimmed, empty notes dropped.
    static func items(_ items: [SaveItem]) -> [ExportItem] {
        items.map { i in
            let note = i.note?.trimmingCharacters(in: .whitespacesAndNewlines)
            return ExportItem(areaId: i.areaId, score: i.score, importance: i.importance,
                              note: (note?.isEmpty ?? true) ? nil : note)
        }
    }

    /// `id` and every area below it (whatever their archived state), cycle-safe.
    static func subtree(of id: String, in areas: [(id: String, parentId: String?)]) -> Set<String> {
        var ids: Set<String> = [id]
        var changed = true
        while changed {
            changed = false
            for a in areas where !ids.contains(a.id) {
                if let p = a.parentId, ids.contains(p) {
                    ids.insert(a.id)
                    changed = true
                }
            }
        }
        return ids
    }
}
