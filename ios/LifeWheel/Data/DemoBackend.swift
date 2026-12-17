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

    /// A full life to show the app off: eight top-level areas with sub-areas up to four levels
    /// deep, scores across the whole range, things that fade (Dusting, Watering the plants), things
    /// you practise (Guitar, Spanish), next steps and a project, and four check-ins over the last
    /// three months.
    static func seedRecords(today: Date = Date()) -> ExportFile {
        let cal = Calendar.current
        let created = ExportCodec.timestamp(cal.date(byAdding: .day, value: -90, to: today) ?? today)
        func ago(_ days: Double) -> String { ExportCodec.timestamp(today.addingTimeInterval(-days * 86_400)) }
        func day(_ offset: Int) -> String { CalendarDate.offset(days: offset, from: today) }
        func a(_ id: String, _ parent: String?, _ name: String, _ order: Int, _ imp: Int,
               kind: AreaKind = .score, every: Int = 7, done: [Double] = [], ten: String = "",
               tasks: [AreaTask] = []) -> ExportArea {
            ExportArea(id: id, parentId: parent, name: name, sortOrder: order, defaultImportance: imp,
                       archivedAt: nil, createdAt: created, updatedAt: created, kind: kind, everyDays: every,
                       doneAt: done.map(ago), tasks: tasks, ten: ten)
        }
        let areas = [
            a("health", nil, "Health & body", 0, 5),
            a("sleep", "health", "Sleep", 0, 5),
            a("bed", "sleep", "Consistent bedtime", 0, 4,
              ten: "In bed by 10:30 on work nights, lights out by 11, and up without snoozing."),
            a("quality", "sleep", "Sleep quality", 1, 4),
            a("winddown", "sleep", "Wind-down routine", 2, 2),
            a("move", "health", "Movement", 1, 4),
            a("strength", "move", "Strength", 0, 3),
            a("upper", "strength", "Upper body", 0, 2),
            a("legs", "strength", "Legs", 1, 2),
            a("core", "strength", "Core", 2, 1),
            a("cardio", "move", "Cardio", 1, 3),
            a("run", "cardio", "Running", 0, 3,
              tasks: [AreaTask(id: "t-10k", title: "Sign up for the spring 10k", due: day(5))]),
            a("cycle", "cardio", "Cycling", 1, 1),
            a("mobility", "move", "Mobility", 2, 2),
            a("food", "health", "Food", 2, 3),
            a("cook", "food", "Cooking at home", 0, 3),
            a("veg", "food", "Vegetables", 1, 2),
            a("sugar", "food", "Less sugar", 2, 2),
            a("mind", "health", "Mind", 3, 4),
            a("stress", "mind", "Stress", 0, 4),
            a("meditate", "mind", "Meditation", 1, 2, kind: .practice, every: 1, done: [1.2, 2.1, 4, 6]),

            a("work", nil, "Work & career", 1, 4),
            a("sat", "work", "Satisfaction", 0, 4),
            a("grow", "work", "Growth", 1, 3),
            a("skills", "grow", "Skills", 0, 3),
            a("swift", "skills", "Swift", 0, 2),
            a("speaking", "skills", "Public speaking", 1, 2,
              tasks: [AreaTask(id: "t-talk", title: "Give a talk at the team meetup", due: day(24), term: .medium)]),
            a("network", "grow", "Network", 1, 2),
            a("load", "work", "Workload", 2, 3),
            a("team", "work", "Team & manager", 3, 3),

            a("money", nil, "Money", 2, 3,
              ten: "Six months of costs saved, and no surprises at the end of the month."),
            a("save", "money", "Savings", 0, 4,
              ten: "Three months of costs put by, and a little more going in every payday.",
              tasks: [AreaTask(id: "t-fund", title: "Build a three-month emergency fund", steps: [
                  TaskStep(id: "s1", title: "Work out a month of costs", doneAt: ago(20)),
                  TaskStep(id: "s2", title: "Open a separate savings account", doneAt: ago(12)),
                  TaskStep(id: "s3", title: "Set up an automatic transfer on payday"),
                  TaskStep(id: "s4", title: "Move the bonus across"),
              ])]),
            a("spend", "money", "Spending", 1, 3),
            a("invest", "money", "Investing", 2, 2),
            a("debt", "money", "Debt", 3, 3),

            a("love", nil, "Partner & love", 3, 4,
              ten: "We talk properly every day, and one evening a week is just ours."),
            a("time", "love", "Quality time", 0, 5,
              ten: "One evening a week that's just ours, phones away, and a trip together every season.",
              tasks: [AreaTask(id: "t-date", title: "Plan a date night this weekend", due: day(2))]),
            a("talk", "love", "Communication", 1, 4),
            a("fun2", "love", "Adventures together", 2, 2),

            a("fam", nil, "Family & friends", 4, 4),
            a("parents", "fam", "Parents", 0, 3),
            a("siblings", "fam", "Siblings", 1, 3,
              tasks: [AreaTask(id: "t-bro", title: "Call my brother")]),
            a("friends", "fam", "Friends", 2, 4),
            a("close", "friends", "Close friends", 0, 4),
            a("old", "friends", "Old friends", 1, 2),
            a("new", "friends", "New people", 2, 1),

            a("fun", nil, "Fun & play", 5, 2),
            a("hobbies", "fun", "Hobbies", 0, 3),
            a("guitar", "hobbies", "Guitar", 0, 3, kind: .practice, every: 2, done: [1, 3.5, 5, 8]),
            a("photo", "hobbies", "Photography", 1, 2),
            a("travel", "fun", "Travel", 1, 3),
            a("games", "fun", "Games", 2, 1),

            a("learn", nil, "Growth & learning", 6, 3),
            a("read", "learn", "Reading", 0, 3),
            a("spanish", "learn", "Spanish", 1, 3, kind: .practice, every: 1, done: [0.6, 2, 3, 5]),
            a("courses", "learn", "Courses", 2, 2),

            a("home", nil, "Home & surroundings", 7, 2),
            a("tidy", "home", "Tidiness", 0, 3),
            a("dust", "tidy", "Dusting", 0, 2, kind: .fading, every: 7, done: [9, 16]),
            a("laundry", "tidy", "Laundry", 1, 3, kind: .fading, every: 4, done: [1, 5]),
            a("plants", "home", "Watering the plants", 1, 2, kind: .fading, every: 3, done: [2, 5]),
            a("repairs", "home", "Repairs", 2, 2,
              tasks: [AreaTask(id: "t-tap", title: "Fix the dripping kitchen tap", due: day(-1))]),
            a("decor", "home", "Making it ours", 3, 1),
        ]
        // Scores in the latest check-in, then how far each was below (+) or above (−) that in the
        // three before, oldest first: a range from 2 to 10, some climbing and some slipping.
        let latest: [String: Int] = [
            "bed": 4, "quality": 6, "winddown": 3, "upper": 7, "legs": 5, "core": 3, "run": 8, "cycle": 6,
            "mobility": 2, "cook": 7, "veg": 5, "sugar": 4, "stress": 5, "meditate": 6,
            "sat": 8, "swift": 9, "speaking": 3, "network": 5, "load": 4, "team": 9,
            "save": 3, "spend": 6, "invest": 5, "debt": 8,
            "time": 4, "talk": 6, "fun2": 7,
            "parents": 8, "siblings": 3, "close": 9, "old": 5, "new": 6,
            "guitar": 7, "photo": 4, "travel": 9, "games": 10,
            "read": 8, "spanish": 4, "courses": 6,
            "tidy": 7, "repairs": 2, "decor": 6,
        ]
        let drift: [String: [Int]] = [
            "bed": [1, 1, 0], "quality": [2, 1, 0], "run": [4, 3, 1], "mobility": [-2, -1, 0],
            "stress": [-2, 1, 1], "sat": [2, 1, 1], "swift": [3, 2, 1], "load": [-2, -1, 1],
            "save": [-1, 0, 0], "debt": [3, 2, 1], "time": [-2, 1, 1], "talk": [1, 2, 1],
            "siblings": [-2, -1, 0], "close": [1, 0, 0], "guitar": [3, 2, 1], "games": [4, 3, 1],
            "travel": [5, 4, 2], "read": [2, 1, 0], "spanish": [2, 1, 1], "repairs": [-3, -2, -1],
            "cook": [3, 1, 0], "team": [1, 1, 0],
        ]
        let tops = ["health", "work", "money", "love", "fam", "fun", "learn", "home"]
        let rows: [(days: Int, importance: [Int], reflection: String, note: (String, String)?)] = [
            (-84, [4, 5, 3, 3, 4, 2, 3, 2], "Busy quarter. Sleep is the first thing to go.", ("work", "Launch month.")),
            (-56, [5, 4, 3, 4, 4, 2, 3, 2], "Started running again. Haven't called my brother in weeks.",
             ("time", "Both working late. We need a proper evening off.")),
            (-27, [5, 4, 4, 5, 4, 2, 3, 2], "Work feels good, but we barely talk at dinner. That's the one to work on.",
             ("time", "Date night every Friday.")),
            (-6, [5, 3, 4, 5, 4, 2, 3, 2], "Booked the trip! Bedtime is still all over the place.",
             ("money", "The trip set savings back. Worth it.")),
        ]
        var checkIns: [ExportCheckIn] = []
        for (n, row) in rows.enumerated() {
            var items: [ExportItem] = []
            for area in areas where area.kind != .fading {
                let imp: Int
                if let t = tops.firstIndex(of: area.id) { imp = row.importance[t] } else { imp = area.defaultImportance }
                let note: String? = (row.note?.0 == area.id) ? row.note?.1 : nil
                let score = latest[area.id].map { base in
                    n == rows.count - 1 ? base : max(0, min(10, base - (drift[area.id]?[n] ?? 0)))
                }
                items.append(ExportItem(areaId: area.id, score: score, importance: imp, note: note))
            }
            let date = CalendarDate.offset(days: row.days, from: today)
            let stamp = "\(date)T12:00:00Z"
            checkIns.append(ExportCheckIn(id: "demo-\(n + 1)", date: date, reflection: row.reflection,
                                          createdAt: stamp, updatedAt: stamp, items: items))
        }
        return ExportFile(exportedAt: Records.now(), areas: areas, checkIns: checkIns)
    }
}
