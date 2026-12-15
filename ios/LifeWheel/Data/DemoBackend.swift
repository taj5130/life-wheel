import Foundation
import LifeWheelCore

/// In-memory backend for demo mode (`DEMO` launch argument, see the LifeWheelDemo scheme) and
/// SwiftUI previews. Nothing is persisted.
final class DemoBackend: Backend, @unchecked Sendable {
    let storage: StorageKind = .demo
    private let lock = NSLock()
    private var areas: [ExportArea]
    private var checkIns: [ExportCheckIn]

    init(seeded: Bool = true) {
        if seeded {
            let seed = DemoBackend.seedRecords()
            areas = seed.areas
            checkIns = seed.checkIns
        } else {
            areas = []
            checkIns = []
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: Data

    func loadAll() async throws -> LoadedData {
        locked {
            LoadedData(areas: self.areas.map(\.area), checkIns: CheckInOrder.sorted(self.checkIns.map(\.checkIn)))
        }
    }

    func saveCheckIn(id: String?, date: String, reflection: String, items: [SaveItem]) async throws -> String {
        let stored = Records.items(items)
        let now = Records.now()
        return try locked { () throws -> String in
            if let id {
                guard let index = self.checkIns.firstIndex(where: { $0.id == id }) else { throw BackendError.notFound }
                self.checkIns[index].date = date
                self.checkIns[index].reflection = reflection
                self.checkIns[index].items = stored
                self.checkIns[index].updatedAt = now
                return id
            }
            let newId = Records.newId()
            self.checkIns.append(ExportCheckIn(id: newId, date: date, reflection: reflection, createdAt: now,
                                               updatedAt: now, items: stored))
            return newId
        }
    }

    func deleteCheckIn(id: String) async throws -> ExportCheckIn? {
        locked { () -> ExportCheckIn? in
            guard let index = self.checkIns.firstIndex(where: { $0.id == id }) else { return nil }
            return self.checkIns.remove(at: index)
        }
    }

    func restoreCheckIn(_ record: ExportCheckIn) async throws {
        locked {
            self.checkIns.removeAll { $0.id == record.id }
            self.checkIns.append(record)
        }
    }

    func addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int) async throws -> Area {
        let now = Records.now()
        let record = ExportArea(id: Records.newId(), parentId: parentId, name: name, sortOrder: sortOrder,
                                defaultImportance: defaultImportance, archivedAt: nil, createdAt: now, updatedAt: now)
        locked { self.areas.append(record) }
        return record.area
    }

    func renameArea(id: String, name: String) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].name = name
                self.areas[i].updatedAt = now
            }
        }
    }

    func setKind(id: String, kind: AreaKind, everyDays: Int) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].kind = kind
                self.areas[i].everyDays = everyDays
                self.areas[i].updatedAt = now
            }
        }
    }

    func setDueMinute(id: String, minute: Int?) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].dueMinute = minute
                self.areas[i].updatedAt = now
            }
        }
    }

    func setFadeDays(id: String, days: Int?) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].fadeDays = days
                self.areas[i].updatedAt = now
            }
        }
    }

    func setReminders(id: String, reminders: AreaReminders) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].reminders = reminders
                self.areas[i].updatedAt = now
            }
        }
    }

    func setTen(id: String, text: String) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].ten = text
                self.areas[i].updatedAt = now
            }
        }
    }

    func setTasks(id: String, tasks: [AreaTask]) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].tasks = tasks
                self.areas[i].updatedAt = now
            }
        }
    }

    func setDoneAt(id: String, doneAt: [String]) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].doneAt = doneAt
                self.areas[i].updatedAt = now
            }
        }
    }

    func setParent(id: String, parentId: String?) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].parentId = parentId
                self.areas[i].updatedAt = now
            }
        }
    }

    func setAlsoUnder(id: String, parentIds: [String]) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].alsoUnder = parentIds
                self.areas[i].updatedAt = now
            }
        }
    }

    func setSortOrder(id: String, sortOrder: Int) async throws {
        let now = Records.now()
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) {
                self.areas[i].sortOrder = sortOrder
                self.areas[i].updatedAt = now
            }
        }
    }

    func archiveArea(id: String) async throws -> [String] {
        let now = Records.now()
        return locked { () -> [String] in
            let branch = Records.subtree(of: id, in: self.areas.map { (id: $0.id, parentId: $0.parentId) })
            var changed: [String] = []
            for i in self.areas.indices where branch.contains(self.areas[i].id) && self.areas[i].archivedAt == nil {
                self.areas[i].archivedAt = now
                self.areas[i].updatedAt = now
                changed.append(self.areas[i].id)
            }
            return changed
        }
    }

    func unarchiveAreas(ids: [String]) async throws {
        let now = Records.now()
        let set = Set(ids)
        locked {
            for i in self.areas.indices where set.contains(self.areas[i].id) {
                self.areas[i].archivedAt = nil
                self.areas[i].updatedAt = now
            }
        }
    }

    func exportAll() async throws -> ExportFile {
        let now = Records.now()
        return locked { ExportFile(exportedAt: now, areas: self.areas, checkIns: self.checkIns) }
    }

    func replaceAll(with file: ExportFile) async throws {
        locked {
            self.areas = file.areas
            self.checkIns = file.checkIns
        }
    }

    func eraseAll() async throws {
        locked {
            self.areas = []
            self.checkIns = []
        }
    }

    // MARK: Seed

    /// The seeded demo data in the in-memory shapes (for previews).
    static func seed(today: Date = Date()) -> LoadedData {
        let records = seedRecords(today: today)
        return LoadedData(areas: records.areas.map(\.area), checkIns: records.checkIns.map(\.checkIn))
    }

    /// The starter areas (with Sleep › Consistent bedtime / Sleep quality and Work sub-areas) and
    /// four check-ins over the last three months with shifting importance.
    static func seedRecords(today: Date = Date()) -> ExportFile {
        let created = ExportCodec.timestamp(Calendar.current.date(byAdding: .day, value: -90, to: today) ?? today)
        func a(_ id: String, _ parent: String?, _ name: String, _ order: Int, _ imp: Int) -> ExportArea {
            ExportArea(id: id, parentId: parent, name: name, sortOrder: order, defaultImportance: imp,
                       archivedAt: nil, createdAt: created, updatedAt: created)
        }
        var areas = [
            a("health", nil, "Health & body", 0, 5),
            a("sleep", "health", "Sleep", 0, 5),
            a("bed", "sleep", "Consistent bedtime", 0, 3),
            a("quality", "sleep", "Sleep quality", 1, 4),
            a("move", "health", "Movement", 1, 4),
            a("food", "health", "Food", 2, 3),
            a("work", nil, "Work & career", 1, 4),
            a("sat", "work", "Satisfaction", 0, 4),
            a("grow", "work", "Growth", 1, 3),
            a("load", "work", "Workload", 2, 3),
            a("money", nil, "Money", 2, 3),
            a("love", nil, "Partner & love", 3, 4),
            a("fam", nil, "Family & friends", 4, 4),
            a("fun", nil, "Fun & play", 5, 2),
            a("learn", nil, "Growth & learning", 6, 3),
            a("home", nil, "Home & surroundings", 7, 2),
        ]
        let tens = [
            "bed": "In bed by 10:30 on work nights, lights out by 11, and up without snoozing.",
            "love": "We talk properly every day, and one evening a week is just ours.",
            "money": "Six months of costs saved, and no surprises at the end of the month.",
        ]
        for i in areas.indices { areas[i].ten = tens[areas[i].id] ?? "" }
        // Top-level importance: health, work, money, love, fam, fun, learn, home.
        let tops = ["health", "work", "money", "love", "fam", "fun", "learn", "home"]
        let rows: [(days: Int, importance: [Int], scores: [String: Int], reflection: String, note: (String, String)?)] = [
            (-84, [4, 5, 3, 3, 4, 2, 3, 2],
             ["bed": 3, "quality": 5, "move": 5, "food": 6, "sat": 6, "grow": 5, "load": 6, "money": 4, "love": 6, "fam": 7, "fun": 3, "learn": 5, "home": 6],
             "Busy quarter. Sleep is the first thing to go.", ("work", "Launch month.")),
            (-56, [5, 4, 3, 4, 4, 2, 3, 2],
             ["bed": 4, "quality": 5, "move": 6, "food": 6, "sat": 6, "grow": 6, "load": 5, "money": 5, "love": 5, "fam": 7, "fun": 4, "learn": 6, "home": 6],
             "Started walking at lunch. Haven't called my brother in weeks.", nil),
            (-27, [5, 4, 3, 5, 4, 2, 3, 2],
             ["bed": 4, "quality": 6, "move": 7, "food": 6, "sat": 7, "grow": 8, "load": 6, "money": 5, "love": 4, "fam": 6, "fun": 3, "learn": 7, "home": 7],
             "Work feels good, but we barely talk at dinner. That's the one to work on.", ("love", "Date night every Friday.")),
            (-6, [5, 3, 3, 5, 4, 1, 3, 2],
             ["bed": 5, "quality": 6, "move": 7, "food": 7, "sat": 7, "grow": 8, "load": 5, "money": 6, "love": 5, "fam": 7, "fun": 9, "learn": 7, "home": 7],
             "Two date nights. Bedtime is still all over the place.", nil),
        ]
        var checkIns: [ExportCheckIn] = []
        for (n, row) in rows.enumerated() {
            var items: [ExportItem] = []
            for area in areas {
                let imp: Int
                if let t = tops.firstIndex(of: area.id) { imp = row.importance[t] } else { imp = area.defaultImportance }
                let note: String? = (row.note?.0 == area.id) ? row.note?.1 : nil
                items.append(ExportItem(areaId: area.id, score: row.scores[area.id], importance: imp, note: note))
            }
            let date = CalendarDate.offset(days: row.days, from: today)
            let stamp = "\(date)T12:00:00Z"
            checkIns.append(ExportCheckIn(id: "demo-\(n + 1)", date: date, reflection: row.reflection,
                                          createdAt: stamp, updatedAt: stamp, items: items))
        }
        return ExportFile(exportedAt: Records.now(), areas: areas, checkIns: checkIns)
    }
}
