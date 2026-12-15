import Foundation
import LifeWheelCore
import SwiftData

// MARK: - SwiftData models

// CloudKit-compatible (so iCloud sync can be switched on): every property has a default or is
// optional, no unique constraints, no relationships. Ids are kept in `uid` because CloudKit cannot
// enforce uniqueness; the backend tolerates duplicates that a sync might create.
// Timestamps are stored as the ISO 8601 strings of the export file, so export/import is lossless.

@Model
final class AreaRecord {
    var uid: String = ""
    var parentId: String?
    var name: String = ""
    var sortOrder: Int = 0
    var defaultImportance: Int = 3
    var archivedAt: String?
    var createdAt: String = ""
    var updatedAt: String = ""
    /// `ExportArea.alsoUnder`, comma-separated (ids never contain a comma).
    var alsoUnderIds: String = ""
    /// `AreaKind` raw value.
    var kind: String = "score"
    var everyDays: Int = 7
    /// `ExportArea.doneAt`, comma-separated ISO timestamps.
    var doneAtList: String = ""
    /// `ExportArea.dueMinute`.
    var dueMinute: Int?
    /// `ExportArea.fadeDays`.
    var fadeDays: Int?
    /// `ExportArea.tasks` as JSON (`[AreaTask]`).
    var tasksData: Data = Data()
    /// `ExportArea.reminders` as JSON (`AreaReminders`); empty for none.
    var remindersData: Data = Data()
    /// `ExportArea.ten`.
    var ten: String = ""

    init(_ a: ExportArea) {
        uid = a.id
        parentId = a.parentId
        name = a.name
        sortOrder = a.sortOrder
        defaultImportance = a.defaultImportance
        archivedAt = a.archivedAt
        createdAt = a.createdAt
        updatedAt = a.updatedAt
        alsoUnderIds = a.alsoUnder.joined(separator: ",")
        kind = a.kind.rawValue
        everyDays = a.everyDays
        doneAtList = a.doneAt.joined(separator: ",")
        dueMinute = a.dueMinute
        fadeDays = a.fadeDays
        tasksData = a.tasks.isEmpty ? Data() : ((try? JSONEncoder().encode(a.tasks)) ?? Data())
        remindersData = a.reminders == .none ? Data() : ((try? JSONEncoder().encode(a.reminders)) ?? Data())
        ten = a.ten
    }

    var record: ExportArea {
        ExportArea(id: uid, parentId: parentId, name: name, sortOrder: sortOrder, defaultImportance: defaultImportance,
                   archivedAt: archivedAt, createdAt: createdAt, updatedAt: updatedAt,
                   alsoUnder: alsoUnderIds.split(separator: ",").map(String.init),
                   kind: AreaKind(rawValue: kind) ?? .score, everyDays: everyDays,
                   doneAt: doneAtList.split(separator: ",").map(String.init), dueMinute: dueMinute, fadeDays: fadeDays,
                   tasks: tasksData.isEmpty ? [] : ((try? JSONDecoder().decode([AreaTask].self, from: tasksData)) ?? []),
                   reminders: remindersData.isEmpty ? .none : ((try? JSONDecoder().decode(AreaReminders.self, from: remindersData)) ?? .none),
                   ten: ten)
    }
}

@Model
final class CheckInRecord {
    var uid: String = ""
    /// "YYYY-MM-DD"
    var date: String = ""
    var reflection: String = ""
    var createdAt: String = ""
    var updatedAt: String = ""
    /// The items as JSON (`[StoredItem]`). Kept inside the check-in so a check-in and its items are
    /// always saved, and synced, as one record.
    var itemsData: Data = Data()

    init(_ c: ExportCheckIn) {
        uid = c.id
        date = c.date
        reflection = c.reflection
        createdAt = c.createdAt
        updatedAt = c.updatedAt
        itemsData = StoredItem.encode(c.items)
    }

    var record: ExportCheckIn {
        ExportCheckIn(id: uid, date: date, reflection: reflection, createdAt: createdAt, updatedAt: updatedAt,
                      items: StoredItem.decode(itemsData))
    }
}

/// One check-in item as stored in `CheckInRecord.itemsData`.
struct StoredItem: Codable {
    var areaId: String
    var score: Int?
    var importance: Int
    var note: String?

    static func encode(_ items: [ExportItem]) -> Data {
        let stored = items.map { StoredItem(areaId: $0.areaId, score: $0.score, importance: $0.importance, note: $0.note) }
        return (try? JSONEncoder().encode(stored)) ?? Data()
    }

    static func decode(_ data: Data) -> [ExportItem] {
        guard !data.isEmpty, let stored = try? JSONDecoder().decode([StoredItem].self, from: data) else { return [] }
        return stored.map { ExportItem(areaId: $0.areaId, score: $0.score, importance: $0.importance, note: $0.note) }
    }
}

// MARK: - Store setup

/// Opens the on-device store, with or without CloudKit sync.
enum LocalStore {
    static var schema: Schema { Schema([AreaRecord.self, CheckInRecord.self]) }

    /// The CloudKit container: "iCloud." + the bundle id (matches LifeWheel/iCloud.entitlements).
    static var cloudKitContainerId: String {
        "iCloud." + (Bundle.main.bundleIdentifier ?? "com.lifewheel.app")
    }

    /// The container for this launch and whether CloudKit sync is on. Falls back to a local-only
    /// store if CloudKit cannot be set up, and to memory if the store cannot be opened at all.
    static func open(cloudKit: Bool) -> (container: ModelContainer, storage: StorageKind, failed: Bool) {
        if cloudKit {
            let config = ModelConfiguration("LifeWheel", schema: schema, isStoredInMemoryOnly: false, allowsSave: true,
                                            cloudKitDatabase: .private(cloudKitContainerId))
            if let container = try? ModelContainer(for: schema, configurations: config) {
                return (container, .iCloud, false)
            }
        }
        let local = ModelConfiguration("LifeWheel", schema: schema, isStoredInMemoryOnly: false, allowsSave: true,
                                       cloudKitDatabase: .none)
        if let container = try? ModelContainer(for: schema, configurations: local) {
            return (container, .device, false)
        }
        let memory = ModelConfiguration("LifeWheelMemory", schema: schema, isStoredInMemoryOnly: true, allowsSave: true,
                                        cloudKitDatabase: .none)
        // An in-memory store with this schema cannot fail short of a programming error.
        let container = try! ModelContainer(for: schema, configurations: memory)
        return (container, .device, true)
    }

    /// Where the on-device store is kept.
    static var storeURL: URL {
        ModelConfiguration("LifeWheel", schema: schema, isStoredInMemoryOnly: false, allowsSave: true, cloudKitDatabase: .none).url
    }

    /// The store's own files in its folder: "LifeWheel.store" and what SQLite keeps beside it.
    private static func storeFiles() -> [URL] {
        let store = storeURL
        let folder = store.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let base = store.lastPathComponent
        let support = "." + store.deletingPathExtension().lastPathComponent + "_SUPPORT"
        return names.filter { $0 == base || $0.hasPrefix(base + "-") || $0 == support }
            .map { folder.appendingPathComponent($0) }
    }

    /// Moves the store's files into a new "Unreadable <time>" folder beside them (nothing is
    /// deleted). Returns that folder, or nil if they could not be moved (then nothing has moved).
    static func setAside(now: Date = Date()) -> URL? {
        let files = storeFiles()
        let stamp = ExportCodec.timestamp(now).replacingOccurrences(of: ":", with: "")
        let folder = storeURL.deletingLastPathComponent().appendingPathComponent("Unreadable " + stamp, isDirectory: true)
        let fm = FileManager.default
        var moved: [(from: URL, to: URL)] = []
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in files {
                let to = folder.appendingPathComponent(file.lastPathComponent)
                try fm.moveItem(at: file, to: to)
                moved.append((file, to))
            }
            return folder
        } catch {
            for m in moved.reversed() { try? fm.moveItem(at: m.to, to: m.from) }
            return nil
        }
    }

    /// Deletes every folder `setAside` has made.
    static func removeSetAside() {
        let folder = storeURL.deletingLastPathComponent()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("Unreadable ") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Undo of `setAside`: puts the files back where they were.
    static func putBack(from folder: URL) {
        let fm = FileManager.default
        let target = storeURL.deletingLastPathComponent()
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let to = target.appendingPathComponent(name)
            try? fm.removeItem(at: to)
            try? fm.moveItem(at: folder.appendingPathComponent(name), to: to)
        }
        try? fm.removeItem(at: folder)
    }
}

// MARK: - Backend

/// SwiftData implementation of the stored data (spec section 2). All store access happens on the
/// main actor through the container's main context; each operation ends with one `save()`, or a
/// rollback if anything fails, so it is atomic.
final class LocalBackend: Backend, @unchecked Sendable {
    private(set) var container: ModelContainer
    private(set) var storage: StorageKind
    /// True when the store could not be opened and the app is running on an empty in-memory store.
    private(set) var openFailed: Bool
    /// Whether this launch asked for iCloud sync.
    let wantsCloudKit: Bool

    init(cloudKit: Bool) {
        wantsCloudKit = cloudKit
        let opened = LocalStore.open(cloudKit: cloudKit)
        container = opened.container
        storage = opened.storage
        openFailed = opened.failed
    }

    /// After the store could not be opened: sets its files aside (see `LocalStore.setAside`) and
    /// opens a new, empty store in their place, which this backend then uses. Returns false, with
    /// the files back where they were, if a new store cannot be opened either.
    @MainActor
    func startAfresh() -> Bool {
        guard openFailed, !wantsCloudKit, let aside = LocalStore.setAside() else { return false }
        let opened = LocalStore.open(cloudKit: false)
        guard !opened.failed else {
            LocalStore.putBack(from: aside)
            return false
        }
        container = opened.container
        storage = opened.storage
        openFailed = false
        return true
    }

    // MARK: Protocol

    func loadAll() async throws -> LoadedData {
        try await MainActor.run {
            let ctx = self.container.mainContext
            let areas = try Self.unique(Self.fetchAreas(ctx).map(\.record))
            let checkIns = try Self.unique(Self.fetchCheckIns(ctx).map(\.record))
            return LoadedData(areas: areas.map(\.area), checkIns: CheckInOrder.sorted(checkIns.map(\.checkIn)))
        }
    }

    func saveCheckIn(id: String?, date: String, reflection: String, items: [SaveItem]) async throws -> String {
        let stored = Records.items(items)
        return try await MainActor.run {
            try self.transaction { ctx -> String in
                let now = Records.now()
                if let id {
                    let matches = try Self.fetchCheckIns(ctx).filter { $0.uid == id }
                    guard !matches.isEmpty else { throw BackendError.notFound }
                    for r in matches {
                        r.date = date
                        r.reflection = reflection
                        r.itemsData = StoredItem.encode(stored)
                        r.updatedAt = now
                    }
                    return id
                }
                let record = ExportCheckIn(id: Records.newId(), date: date, reflection: reflection,
                                           createdAt: now, updatedAt: now, items: stored)
                ctx.insert(CheckInRecord(record))
                return record.id
            }
        }
    }

    func deleteCheckIn(id: String) async throws -> ExportCheckIn? {
        try await MainActor.run {
            try self.transaction { ctx -> ExportCheckIn? in
                let matches = try Self.fetchCheckIns(ctx).filter { $0.uid == id }
                let deleted = Self.unique(matches.map(\.record)).first
                for r in matches { ctx.delete(r) }
                return deleted
            }
        }
    }

    func restoreCheckIn(_ record: ExportCheckIn) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                for r in try Self.fetchCheckIns(ctx) where r.uid == record.id { ctx.delete(r) }
                ctx.insert(CheckInRecord(record))
            }
        }
    }

    func addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int) async throws -> Area {
        try await MainActor.run {
            try self.transaction { ctx -> Area in
                let now = Records.now()
                let record = ExportArea(id: Records.newId(), parentId: parentId, name: name, sortOrder: sortOrder,
                                        defaultImportance: defaultImportance, archivedAt: nil, createdAt: now, updatedAt: now)
                ctx.insert(AreaRecord(record))
                return record.area
            }
        }
    }

    func renameArea(id: String, name: String) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.name = name
                    r.updatedAt = now
                }
            }
        }
    }

    func setKind(id: String, kind: AreaKind, everyDays: Int) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.kind = kind.rawValue
                    r.everyDays = everyDays
                    r.updatedAt = now
                }
            }
        }
    }

    func setDoneAt(id: String, doneAt: [String]) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.doneAtList = doneAt.joined(separator: ",")
                    r.updatedAt = now
                }
            }
        }
    }

    func setDueMinute(id: String, minute: Int?) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.dueMinute = minute
                    r.updatedAt = now
                }
            }
        }
    }

    func setFadeDays(id: String, days: Int?) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.fadeDays = days
                    r.updatedAt = now
                }
            }
        }
    }

    func setReminders(id: String, reminders: AreaReminders) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.remindersData = reminders == .none ? Data() : try JSONEncoder().encode(reminders)
                    r.updatedAt = now
                }
            }
        }
    }

    func setTen(id: String, text: String) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.ten = text
                    r.updatedAt = now
                }
            }
        }
    }

    func setTasks(id: String, tasks: [AreaTask]) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.tasksData = tasks.isEmpty ? Data() : try JSONEncoder().encode(tasks)
                    r.updatedAt = now
                }
            }
        }
    }

    func setParent(id: String, parentId: String?) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.parentId = parentId
                    r.updatedAt = now
                }
            }
        }
    }

    func setAlsoUnder(id: String, parentIds: [String]) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.alsoUnderIds = parentIds.joined(separator: ",")
                    r.updatedAt = now
                }
            }
        }
    }

    func setSortOrder(id: String, sortOrder: Int) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where r.uid == id {
                    r.sortOrder = sortOrder
                    r.updatedAt = now
                }
            }
        }
    }

    func archiveArea(id: String) async throws -> [String] {
        try await MainActor.run {
            try self.transaction { ctx -> [String] in
                let now = Records.now()
                let all = try Self.fetchAreas(ctx)
                let branch = Records.subtree(of: id, in: all.map { (id: $0.uid, parentId: $0.parentId) })
                var changed: [String] = []
                for r in all where branch.contains(r.uid) && r.archivedAt == nil {
                    r.archivedAt = now
                    r.updatedAt = now
                    if !changed.contains(r.uid) { changed.append(r.uid) }
                }
                return changed
            }
        }
    }

    func unarchiveAreas(ids: [String]) async throws {
        let set = Set(ids)
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                let now = Records.now()
                for r in try Self.fetchAreas(ctx) where set.contains(r.uid) {
                    r.archivedAt = nil
                    r.updatedAt = now
                }
            }
        }
    }

    func exportAll() async throws -> ExportFile {
        try await MainActor.run {
            let ctx = self.container.mainContext
            let areas = try Self.unique(Self.fetchAreas(ctx).map(\.record))
            let checkIns = try Self.unique(Self.fetchCheckIns(ctx).map(\.record))
            return ExportFile(exportedAt: Records.now(), areas: areas, checkIns: checkIns)
        }
    }

    func replaceAll(with file: ExportFile) async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                for r in try Self.fetchAreas(ctx) { ctx.delete(r) }
                for r in try Self.fetchCheckIns(ctx) { ctx.delete(r) }
                for a in file.areas { ctx.insert(AreaRecord(a)) }
                for c in file.checkIns { ctx.insert(CheckInRecord(c)) }
            }
        }
    }

    func eraseAll() async throws {
        try await MainActor.run {
            try self.transaction { ctx -> Void in
                for r in try Self.fetchAreas(ctx) { ctx.delete(r) }
                for r in try Self.fetchCheckIns(ctx) { ctx.delete(r) }
            }
        }
    }

    // MARK: Helpers

    /// Runs `body` on the main context and saves once; on any error, rolls back and rethrows.
    @MainActor
    private func transaction<T>(_ body: (ModelContext) throws -> T) throws -> T {
        let ctx = container.mainContext
        do {
            let result = try body(ctx)
            try ctx.save()
            return result
        } catch {
            ctx.rollback()
            throw error
        }
    }

    @MainActor
    private static func fetchAreas(_ ctx: ModelContext) throws -> [AreaRecord] {
        try ctx.fetch(FetchDescriptor<AreaRecord>())
    }

    @MainActor
    private static func fetchCheckIns(_ ctx: ModelContext) throws -> [CheckInRecord] {
        try ctx.fetch(FetchDescriptor<CheckInRecord>())
    }

    /// One record per id (a sync can produce duplicates): the most recently updated wins.
    private static func unique(_ list: [ExportArea]) -> [ExportArea] {
        var best: [String: ExportArea] = [:]
        var order: [String] = []
        for a in list {
            if let current = best[a.id] {
                if a.updatedAt > current.updatedAt { best[a.id] = a }
            } else {
                best[a.id] = a
                order.append(a.id)
            }
        }
        return order.compactMap { best[$0] }
    }

    private static func unique(_ list: [ExportCheckIn]) -> [ExportCheckIn] {
        var best: [String: ExportCheckIn] = [:]
        var order: [String] = []
        for c in list {
            if let current = best[c.id] {
                if c.updatedAt > current.updatedAt { best[c.id] = c }
            } else {
                best[c.id] = c
                order.append(c.id)
            }
        }
        return order.compactMap { best[$0] }
    }
}
