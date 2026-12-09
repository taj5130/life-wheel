import Foundation
import LifeWheelCore

/// In-memory backend for demo mode (`DEMO` launch argument or empty Secrets) and SwiftUI previews.
/// Always signed in; nothing is persisted.
final class DemoBackend: Backend, @unchecked Sendable {
    let isDemo = true
    private let lock = NSLock()
    private var areas: [Area]
    private var checkIns: [CheckIn]
    private var signedIn = true
    private var continuations: [UUID: AsyncStream<AuthUser?>.Continuation] = [:]
    private var counter = 0

    static let demoUser = AuthUser(id: "demo", email: "demo@example.com", provider: "demo")

    init(seeded: Bool = true) {
        if seeded {
            let seed = DemoBackend.seed()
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

    private func newId(_ prefix: String) -> String {
        locked { () -> String in
            self.counter += 1
            return "\(prefix)-\(self.counter)-\(UUID().uuidString.prefix(8).lowercased())"
        }
    }

    // MARK: Auth

    func authUpdates() -> AsyncStream<AuthUser?> {
        let id = UUID()
        return AsyncStream { continuation in
            let current: AuthUser? = self.locked { () -> AuthUser? in
                self.continuations[id] = continuation
                return self.signedIn ? DemoBackend.demoUser : nil
            }
            continuation.yield(current)
            continuation.onTermination = { [weak self] _ in
                self?.locked { _ = self?.continuations.removeValue(forKey: id) }
            }
        }
    }

    private func setSignedIn(_ value: Bool) {
        let targets: [AsyncStream<AuthUser?>.Continuation] = locked { () -> [AsyncStream<AuthUser?>.Continuation] in
            self.signedIn = value
            return Array(self.continuations.values)
        }
        for c in targets { c.yield(value ? Self.demoUser : nil) }
    }

    func signInWithApple(idToken: String, rawNonce: String) async throws { setSignedIn(true) }
    func signInWithGoogle() async throws { setSignedIn(true) }
    func signIn(email: String, password: String) async throws { setSignedIn(true) }
    func signUp(email: String, password: String) async throws -> SignUpResult { setSignedIn(true); return .signedIn }
    func sendPasswordReset(email: String) async throws {}
    func sendEmailCode(email: String) async throws {}
    func verifyEmailCode(email: String, code: String) async throws { setSignedIn(true) }
    func updatePassword(_ password: String) async throws {}
    func handleOpenURL(_ url: URL) async throws {}
    func signOut() async throws { setSignedIn(false) }

    func deleteAccount() async throws {
        locked {
            self.areas = []
            self.checkIns = []
        }
        setSignedIn(false)
    }

    // MARK: Data

    func loadAll() async throws -> LoadedData {
        locked { LoadedData(areas: self.areas, checkIns: CheckInOrder.sorted(self.checkIns)) }
    }

    func saveCheckIn(id: String?, date: String, reflection: String, items: [SaveItem]) async throws -> String {
        var map: [String: CheckInItem] = [:]
        for i in items {
            let note = i.note?.trimmingCharacters(in: .whitespacesAndNewlines)
            map[i.areaId] = CheckInItem(score: i.score.map(Double.init), importance: i.importance,
                                        note: (note?.isEmpty ?? true) ? nil : note)
        }
        let checkInId = id ?? newId("c")
        let now = ISO8601DateFormatter().string(from: Date())
        return try locked { () throws -> String in
            if let id {
                guard let index = self.checkIns.firstIndex(where: { $0.id == id }) else { throw DemoError.notFound }
                self.checkIns[index].date = date
                self.checkIns[index].reflection = reflection
                self.checkIns[index].items = map
            } else {
                self.checkIns.append(CheckIn(id: checkInId, date: date, createdAt: now, reflection: reflection, items: map))
            }
            return checkInId
        }
    }

    func deleteCheckIn(id: String) async throws {
        locked { self.checkIns.removeAll { $0.id == id } }
    }

    func addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int) async throws -> Area {
        let area = Area(id: newId("a"), parentId: parentId, name: name, sortOrder: sortOrder, defaultImportance: defaultImportance)
        locked { self.areas.append(area) }
        return area
    }

    func renameArea(id: String, name: String) async throws {
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) { self.areas[i].name = name }
        }
    }

    func setSortOrder(id: String, sortOrder: Int) async throws {
        locked {
            if let i = self.areas.firstIndex(where: { $0.id == id }) { self.areas[i].sortOrder = sortOrder }
        }
    }

    func setArchived(id: String, archived: Bool) async throws {
        locked {
            // The whole branch, like the set_area_archived RPC (including already archived children).
            var ids: Set<String> = [id]
            var changed = true
            while changed {
                changed = false
                for a in self.areas where !ids.contains(a.id) {
                    if let p = a.parentId, ids.contains(p) {
                        ids.insert(a.id)
                        changed = true
                    }
                }
            }
            for i in self.areas.indices where ids.contains(self.areas[i].id) {
                self.areas[i].archived = archived
            }
        }
    }

    enum DemoError: Error { case notFound }

    // MARK: Seed

    /// The starter areas (with Sleep › Consistent bedtime / Sleep quality and Work sub-areas) and
    /// four check-ins over the last three months with shifting importance.
    static func seed(today: Date = Date()) -> LoadedData {
        func a(_ id: String, _ parent: String?, _ name: String, _ order: Int, _ imp: Int) -> Area {
            Area(id: id, parentId: parent, name: name, sortOrder: order, defaultImportance: imp)
        }
        let areas = [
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
        // Top-level importance: health, work, money, love, fam, fun, learn, home.
        let tops = ["health", "work", "money", "love", "fam", "fun", "learn", "home"]
        let rows: [(days: Int, importance: [Int], scores: [String: Double], reflection: String, note: (String, String)?)] = [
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
        var checkIns: [CheckIn] = []
        for (n, row) in rows.enumerated() {
            var items: [String: CheckInItem] = [:]
            for area in areas {
                let imp: Int
                if let t = tops.firstIndex(of: area.id) { imp = row.importance[t] } else { imp = area.defaultImportance }
                items[area.id] = CheckInItem(score: row.scores[area.id], importance: imp, note: nil)
            }
            if let note = row.note { items[note.0]?.note = note.1 }
            let date = CalendarDate.offset(days: row.days, from: today)
            checkIns.append(CheckIn(id: "demo-\(n + 1)", date: date, createdAt: "\(date)T12:00:00Z",
                                    reflection: row.reflection, items: items))
        }
        return LoadedData(areas: areas, checkIns: checkIns)
    }
}
