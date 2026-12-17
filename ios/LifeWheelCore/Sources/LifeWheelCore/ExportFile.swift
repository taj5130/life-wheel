import Foundation

// The export file, version 1 (spec/export-format.md): stored records, writing and validated reading.
// Foundation only. Timestamps are kept as the ISO 8601 strings they were written with, so an
// export of an import is byte-for-byte the same file.

/// An area as stored and exported (spec section 2, "Stored records").
public struct ExportArea: Hashable, Sendable {
    public var id: String
    public var parentId: String?
    public var name: String
    public var sortOrder: Int
    public var defaultImportance: Int
    /// ISO 8601 timestamp, or nil for an active area.
    public var archivedAt: String?
    public var createdAt: String
    public var updatedAt: String
    /// Other areas it also shows under (see `Area.alsoUnder`). Written only when there are any.
    public var alsoUnder: [String]
    /// "score" or "fading" (see `AreaKind`); only "fading" is written.
    public var kind: AreaKind
    /// Whole days; written for a fading area.
    public var everyDays: Int
    /// ISO 8601 timestamps of each "Did it"; written when there are any.
    public var doneAt: [String]
    /// Minutes after midnight it is due by (see `Area.dueMinute`); written when set.
    public var dueMinute: Int?
    /// Days from due to 0 (see `Area.fadeDays`); written when set.
    public var fadeDays: Int?
    /// One-off tasks, the ones ticked off included; written when there are any.
    public var tasks: [AreaTask]
    /// Notifications around its due date (see `Area.reminders`); the ones that are on are
    /// written, with their time of day when it is not the usual one.
    public var reminders: AreaReminders
    /// What a 10 looks like (see `Area.ten`); written when there is any.
    public var ten: String

    public init(id: String, parentId: String?, name: String, sortOrder: Int, defaultImportance: Int,
                archivedAt: String?, createdAt: String, updatedAt: String, alsoUnder: [String] = [],
                kind: AreaKind = .score, everyDays: Int = Int(Fading.defaultEvery), doneAt: [String] = [],
                dueMinute: Int? = nil, fadeDays: Int? = nil, tasks: [AreaTask] = [],
                reminders: AreaReminders = .none, ten: String = "") {
        self.id = id
        self.parentId = parentId
        self.name = name
        self.sortOrder = sortOrder
        self.defaultImportance = defaultImportance
        self.archivedAt = archivedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.alsoUnder = alsoUnder
        self.kind = kind
        self.everyDays = everyDays
        self.doneAt = doneAt
        self.dueMinute = dueMinute
        self.fadeDays = fadeDays
        self.tasks = tasks
        self.reminders = reminders
        self.ten = ten
    }

    /// The in-memory shape used for scoring.
    public var area: Area {
        Area(id: id, parentId: parentId, name: name, sortOrder: sortOrder,
             defaultImportance: defaultImportance, archived: archivedAt != nil, alsoUnder: alsoUnder,
             kind: kind, everyDays: Double(everyDays), doneAt: doneAt.compactMap(ExportCodec.date(fromTimestamp:)).sorted(), dueMinute: dueMinute, fadeDays: fadeDays.map(Double.init), tasks: tasks, reminders: reminders, ten: ten)
    }
}

/// One area's values in a stored check-in.
public struct ExportItem: Hashable, Sendable {
    public var areaId: String
    public var score: Int?
    public var importance: Int
    public var note: String?

    public init(areaId: String, score: Int?, importance: Int, note: String?) {
        self.areaId = areaId
        self.score = score
        self.importance = importance
        self.note = note
    }
}

/// A check-in as stored and exported.
public struct ExportCheckIn: Hashable, Sendable {
    public var id: String
    /// "YYYY-MM-DD"
    public var date: String
    public var reflection: String
    public var createdAt: String
    public var updatedAt: String
    public var items: [ExportItem]

    public init(id: String, date: String, reflection: String, createdAt: String, updatedAt: String, items: [ExportItem]) {
        self.id = id
        self.date = date
        self.reflection = reflection
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.items = items
    }

    /// The in-memory shape used for scoring.
    public var checkIn: CheckIn {
        var map: [String: CheckInItem] = [:]
        for i in items {
            map[i.areaId] = CheckInItem(score: i.score.map(Double.init), importance: i.importance, note: i.note)
        }
        return CheckIn(id: id, date: date, createdAt: createdAt, reflection: reflection, items: map)
    }
}

/// The whole export file.
public struct ExportFile: Hashable, Sendable {
    public static let format = "life-wheel"
    public static let version = 1

    public var exportedAt: String
    /// All areas, archived ones included.
    public var areas: [ExportArea]
    public var checkIns: [ExportCheckIn]

    public init(exportedAt: String, areas: [ExportArea], checkIns: [ExportCheckIn]) {
        self.exportedAt = exportedAt
        self.areas = areas
        self.checkIns = checkIns
    }

    /// The same data with areas in tree order (depth first, archived areas included), check-ins by
    /// date then createdAt, and each check-in's items in the areas' tree order (export-format.md, "Writers").
    public func inWritingOrder() -> ExportFile {
        let ordered = ExportFile.treeOrder(areas)
        var rank: [String: Int] = [:]
        for (i, a) in ordered.enumerated() where rank[a.id] == nil { rank[a.id] = i }
        let sortedCheckIns = checkIns.enumerated()
            .sorted { x, y in
                let a = x.element, b = y.element
                if a.date != b.date { return a.date < b.date }
                if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                return x.offset < y.offset
            }
            .map { pair -> ExportCheckIn in
                var c = pair.element
                c.items = c.items.enumerated()
                    .sorted { x, y in
                        let rx = rank[x.element.areaId] ?? Int.max
                        let ry = rank[y.element.areaId] ?? Int.max
                        if rx != ry { return rx < ry }
                        if x.element.areaId != y.element.areaId { return x.element.areaId < y.element.areaId }
                        return x.offset < y.offset
                    }
                    .map(\.element)
                return c
            }
        return ExportFile(exportedAt: exportedAt, areas: ordered, checkIns: sortedCheckIns)
    }

    /// Depth-first tree order of all areas (siblings by sortOrder, name, id, as in scoring rule 1).
    /// Areas whose parent is not in the list are roots; anything unreachable (a cycle) goes last.
    static func treeOrder(_ all: [ExportArea]) -> [ExportArea] {
        let ids = Set(all.map(\.id))
        var kids: [String: [ExportArea]] = [:]
        var roots: [ExportArea] = []
        for a in all {
            if let p = a.parentId, p != a.id, ids.contains(p) {
                kids[p, default: []].append(a)
            } else {
                roots.append(a)
            }
        }
        let less: (ExportArea, ExportArea) -> Bool = { AreaTree.treeOrder($0.area, $1.area) }
        var out: [ExportArea] = []
        var seen = Set<String>()
        func visit(_ a: ExportArea) {
            guard !seen.contains(a.id) else { return }
            seen.insert(a.id)
            out.append(a)
            for k in (kids[a.id] ?? []).sorted(by: less) { visit(k) }
        }
        for r in roots.sorted(by: less) { visit(r) }
        for a in all where !seen.contains(a.id) {
            seen.insert(a.id)
            out.append(a)
        }
        return out
    }
}

/// Why an import was rejected. `message` is shown to the person as is.
public struct ImportError: Error, Equatable, LocalizedError, Sendable {
    public let message: String

    public init(_ message: String) { self.message = message }

    public var errorDescription: String? { message }

    // The exact messages of export-format.md, "Validation on import".
    public static let notExport = ImportError("This isn't a Life Wheel export file.")
    public static let newerVersion = ImportError("This file is from a newer version of Life Wheel. Update the app and try again.")
    public static func notAList(_ field: String) -> ImportError {
        ImportError("The file is damaged: \(field) is missing or not a list.")
    }
    public static let badId = ImportError("The file is damaged: duplicate or missing id.")
    public static let noName = ImportError("The file is damaged: an area has no name.")
    public static let missingParent = ImportError("The file is damaged: an area's parent is missing.")
    public static let importanceRange = ImportError("The file is damaged: importance out of range.")
    public static let scoreRange = ImportError("The file is damaged: score out of range.")
    public static let badDate = ImportError("The file is damaged: bad check-in date.")
    public static let missingArea = ImportError("The file is damaged: a check-in refers to a missing area.")
}

/// Writing and reading the export file.
public enum ExportCodec {
    // MARK: Names and timestamps

    /// "life-wheel-YYYY-MM-DD.json" for the local date of `date`.
    public static func fileName(for date: Date = Date(), calendar: Calendar = .current) -> String {
        "life-wheel-\(CalendarDate.string(from: date, calendar: calendar)).json"
    }

    /// An ISO 8601 UTC timestamp with a "Z", e.g. "2026-12-09T18:30:00Z".
    public static func timestamp(_ date: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    /// Parses a timestamp written by `timestamp(_:)` (fractional seconds allowed).
    public static func date(fromTimestamp s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    // MARK: Writing

    /// The file as UTF-8 JSON: keys in the documented order, arrays in tree / date order,
    /// two-space indentation and a final newline (the same text as JavaScript's
    /// `JSON.stringify(file, null, 2) + "\n"`).
    public static func encode(_ file: ExportFile) -> Data {
        Data(encodeString(file).utf8)
    }

    public static func encodeString(_ file: ExportFile) -> String {
        let f = file.inWritingOrder()
        let root: [(String, Out)] = [
            ("format", .string(ExportFile.format)),
            ("version", .int(ExportFile.version)),
            ("exportedAt", .string(f.exportedAt)),
            ("areas", .array(f.areas.map(areaJSON))),
            ("checkIns", .array(f.checkIns.map(checkInJSON))),
        ]
        var s = ""
        write(.object(root), indent: "", into: &s)
        s += "\n"
        return s
    }

    private static func areaJSON(_ a: ExportArea) -> Out {
        var pairs: [(String, Out)] = [
            ("id", .string(a.id)),
            ("parentId", nullable(a.parentId)),
            ("name", .string(a.name)),
            ("sortOrder", .int(a.sortOrder)),
            ("defaultImportance", .int(a.defaultImportance)),
            ("archivedAt", nullable(a.archivedAt)),
            ("createdAt", .string(a.createdAt)),
            ("updatedAt", .string(a.updatedAt)),
        ]
        if !a.alsoUnder.isEmpty {
            pairs.insert(("alsoUnder", .array(a.alsoUnder.map { .string($0) })), at: 2)
        }
        if a.kind.isRepeating {
            pairs.append(("kind", .string(a.kind.rawValue)))
            pairs.append(("everyDays", .int(a.everyDays)))
            if let m = a.dueMinute { pairs.append(("dueMinute", .int(m))) }
            if let f = a.fadeDays { pairs.append(("fadeDays", .int(f))) }
        }
        if !a.doneAt.isEmpty {
            pairs.append(("doneAt", .array(a.doneAt.map { .string($0) })))
        }
        if !a.tasks.isEmpty {
            pairs.append(("tasks", .array(a.tasks.map { t in
                var o: [(String, Out)] = [("id", .string(t.id)), ("title", .string(t.title))]
                if let due = t.due { o.append(("due", .string(due))) }
                if t.term != .short { o.append(("term", .string(t.term.rawValue))) }
                if let i = t.importance { o.append(("importance", .int(i))) }
                if !t.steps.isEmpty {
                    o.append(("steps", .array(t.steps.map { s in
                        var step: [(String, Out)] = [("id", .string(s.id)), ("title", .string(s.title))]
                        if let at = s.doneAt { step.append(("doneAt", .string(at))) }
                        return .object(step)
                    })))
                }
                if let at = t.doneAt { o.append(("doneAt", .string(at))) }
                return .object(o)
            })))
        }
        if a.reminders.isOn {
            var o: [(String, Out)] = []
            if a.reminders.before { o.append(("beforeMinutes", .int(a.reminders.beforeMinutes))) }
            if a.reminders.atDue { o.append(("atDue", .int(1))) }
            if a.reminders.after { o.append(("afterMinutes", .int(a.reminders.afterMinutes))) }
            if a.reminders.minute != AreaReminders.defaultMinute { o.append(("minute", .int(a.reminders.minute))) }
            pairs.append(("reminders", .object(o)))
        }
        if !a.ten.isEmpty { pairs.append(("ten", .string(a.ten))) }
        return .object(pairs)
    }

    private static func checkInJSON(_ c: ExportCheckIn) -> Out {
        let pairs: [(String, Out)] = [
            ("id", .string(c.id)),
            ("date", .string(c.date)),
            ("reflection", .string(c.reflection)),
            ("createdAt", .string(c.createdAt)),
            ("updatedAt", .string(c.updatedAt)),
            ("items", .array(c.items.map(itemJSON))),
        ]
        return .object(pairs)
    }

    private static func itemJSON(_ i: ExportItem) -> Out {
        let score: Out
        if let v = i.score { score = .int(v) } else { score = .null }
        let pairs: [(String, Out)] = [
            ("areaId", .string(i.areaId)),
            ("score", score),
            ("importance", .int(i.importance)),
            ("note", nullable(i.note)),
        ]
        return .object(pairs)
    }

    private static func nullable(_ s: String?) -> Out {
        if let s { return .string(s) }
        return .null
    }

    /// A JSON value with ordered object keys, for writing.
    indirect enum Out {
        case null
        case int(Int)
        case string(String)
        case array([Out])
        case object([(String, Out)])
    }

    static func write(_ v: Out, indent: String, into s: inout String) {
        switch v {
        case .null:
            s += "null"
        case let .int(n):
            s += String(n)
        case let .string(t):
            s += quote(t)
        case let .array(list):
            if list.isEmpty {
                s += "[]"
                return
            }
            let inner = indent + "  "
            s += "[\n"
            for (i, x) in list.enumerated() {
                s += inner
                write(x, indent: inner, into: &s)
                s += i < list.count - 1 ? ",\n" : "\n"
            }
            s += indent + "]"
        case let .object(pairs):
            if pairs.isEmpty {
                s += "{}"
                return
            }
            let inner = indent + "  "
            s += "{\n"
            for (i, pair) in pairs.enumerated() {
                s += inner + quote(pair.0) + ": "
                write(pair.1, indent: inner, into: &s)
                s += i < pairs.count - 1 ? ",\n" : "\n"
            }
            s += indent + "}"
        }
    }

    /// A JSON string literal, escaped like JavaScript's JSON.stringify.
    static func quote(_ t: String) -> String {
        var s = "\""
        for u in t.unicodeScalars {
            switch u {
            case "\"": s += "\\\""
            case "\\": s += "\\\\"
            case "\n": s += "\\n"
            case "\r": s += "\\r"
            case "\t": s += "\\t"
            case "\u{08}": s += "\\b"
            case "\u{0C}": s += "\\f"
            default:
                if u.value < 0x20 {
                    let hex = String(u.value, radix: 16)
                    s += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    s.unicodeScalars.append(u)
                }
            }
        }
        s += "\""
        return s
    }

    // MARK: Reading

    /// Parses and validates a file. Throws an `ImportError` with the message for the first problem
    /// (rules checked in the order of the table in export-format.md); nothing is returned on failure.
    public static func decode(_ data: Data, now: Date = Date()) throws -> ExportFile {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case let .object(root) = value else { throw ImportError.notExport }
        guard case let .string(format)? = root["format"], format == ExportFile.format else { throw ImportError.notExport }
        guard case let .number(version)? = root["version"] else { throw ImportError.notExport }
        if version > Double(ExportFile.version) { throw ImportError.newerVersion }
        guard version == Double(ExportFile.version) else { throw ImportError.notExport }

        guard case let .array(rawAreas)? = root["areas"] else { throw ImportError.notAList("areas") }
        guard case let .array(rawCheckIns)? = root["checkIns"] else { throw ImportError.notAList("checkIns") }

        var areaObjects: [[String: JSONValue]] = []
        for v in rawAreas {
            guard case let .object(o) = v else { throw ImportError.badId }
            areaObjects.append(o)
        }
        var checkInObjects: [[String: JSONValue]] = []
        var itemObjects: [[[String: JSONValue]]] = []
        for v in rawCheckIns {
            guard case let .object(o) = v else { throw ImportError.badId }
            checkInObjects.append(o)
            guard case let .array(rawItems)? = o["items"] else { throw ImportError.notAList("items") }
            var list: [[String: JSONValue]] = []
            for item in rawItems {
                guard case let .object(io) = item else { throw ImportError.missingArea }
                list.append(io)
            }
            itemObjects.append(list)
        }

        let exportedAt: String
        if case let .string(s)? = root["exportedAt"], !s.isEmpty { exportedAt = s } else { exportedAt = timestamp(now) }

        // Ids: non-empty strings of at most 64 characters, unique within their array.
        let areaIds = try uniqueIds(areaObjects)
        let checkInIds = try uniqueIds(checkInObjects)

        // Names.
        var names: [String] = []
        for o in areaObjects {
            guard case let .string(raw)? = o["name"] else { throw ImportError.noName }
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...60).contains(name.count) else { throw ImportError.noName }
            names.append(name)
        }

        // Parents: null or another area in the file, and no cycles.
        let idSet = Set(areaIds)
        var parents: [String: String] = [:]
        var parentIds: [String?] = []
        for (i, o) in areaObjects.enumerated() {
            switch o["parentId"] {
            case nil, .null?:
                parentIds.append(nil)
            case let .string(p)?:
                guard p != areaIds[i], idSet.contains(p) else { throw ImportError.missingParent }
                parents[areaIds[i]] = p
                parentIds.append(p)
            default:
                throw ImportError.missingParent
            }
        }
        for id in areaIds {
            var seen: Set<String> = [id]
            var current = parents[id]
            while let p = current {
                if seen.contains(p) { throw ImportError.missingParent }
                seen.insert(p)
                current = parents[p]
            }
        }

        // Importance (areas, then items).
        var defaultImportance: [Int] = []
        for o in areaObjects {
            guard let v = integer(o["defaultImportance"]), (0...5).contains(v) else { throw ImportError.importanceRange }
            defaultImportance.append(v)
        }
        for list in itemObjects {
            for io in list {
                guard let v = integer(io["importance"]), (0...5).contains(v) else { throw ImportError.importanceRange }
            }
        }

        // Scores: null (or absent) or an integer 0 to 10.
        for list in itemObjects {
            for io in list {
                switch io["score"] {
                case nil, .null?:
                    break
                default:
                    guard let v = integer(io["score"]), (0...10).contains(v) else { throw ImportError.scoreRange }
                }
            }
        }

        // Dates.
        var dates: [String] = []
        for o in checkInObjects {
            guard case let .string(d)? = o["date"], isCalendarDate(d) else { throw ImportError.badDate }
            dates.append(d)
        }

        // Items refer to areas in the file.
        for list in itemObjects {
            for io in list {
                guard case let .string(a)? = io["areaId"], idSet.contains(a) else { throw ImportError.missingArea }
            }
        }

        // All valid: build the records (lenient on optional fields).
        var areas: [ExportArea] = []
        for (i, o) in areaObjects.enumerated() {
            areas.append(ExportArea(
                id: areaIds[i],
                parentId: parentIds[i],
                name: names[i],
                sortOrder: integer(o["sortOrder"]) ?? i,
                defaultImportance: defaultImportance[i],
                archivedAt: nonEmptyString(o["archivedAt"]),
                createdAt: nonEmptyString(o["createdAt"]) ?? exportedAt,
                updatedAt: nonEmptyString(o["updatedAt"]) ?? exportedAt,
                alsoUnder: links(o["alsoUnder"], of: areaIds[i], in: idSet),
                kind: string(o["kind"]).flatMap(AreaKind.init(rawValue:)) ?? .score,
                everyDays: integer(o["everyDays"]).map { max(1, min(3650, $0)) } ?? Int(Fading.defaultEvery),
                doneAt: {
                    guard case let .array(list)? = o["doneAt"] else { return [] }
                    return list.compactMap { x in
                        if case let .string(t) = x, ExportCodec.date(fromTimestamp: t) != nil { return t }
                        return nil
                    }
                }(),
                dueMinute: integer(o["dueMinute"]).flatMap { (0..<1440).contains($0) ? $0 : nil },
                fadeDays: integer(o["fadeDays"]).map { max(1, min(3650, $0)) },
                tasks: tasks(o["tasks"]),
                reminders: reminders(o["reminders"]),
                ten: string(o["ten"]).map(Area.cleanTen) ?? ""
            ))
        }
        var checkIns: [ExportCheckIn] = []
        for (i, o) in checkInObjects.enumerated() {
            var items: [ExportItem] = []
            var seenAreas = Set<String>()
            for io in itemObjects[i] {
                guard case let .string(areaId)? = io["areaId"], let importance = integer(io["importance"]) else { continue }
                // One item per area: a repeated area keeps its first item.
                guard !seenAreas.contains(areaId) else { continue }
                seenAreas.insert(areaId)
                items.append(ExportItem(areaId: areaId, score: integer(io["score"]), importance: importance,
                                        note: string(io["note"])))
            }
            checkIns.append(ExportCheckIn(
                id: checkInIds[i],
                date: dates[i],
                reflection: string(o["reflection"]) ?? "",
                createdAt: nonEmptyString(o["createdAt"]) ?? exportedAt,
                updatedAt: nonEmptyString(o["updatedAt"]) ?? exportedAt,
                items: items
            ))
        }
        return ExportFile(exportedAt: exportedAt, areas: areas, checkIns: checkIns)
    }

    private static func uniqueIds(_ objects: [[String: JSONValue]]) throws -> [String] {
        var ids: [String] = []
        var seen = Set<String>()
        for o in objects {
            guard case let .string(id)? = o["id"], !id.isEmpty, id.count <= 64, !seen.contains(id) else {
                throw ImportError.badId
            }
            seen.insert(id)
            ids.append(id)
        }
        return ids
    }

    /// A whole number (6 or 6.0), or nil.
    private static func integer(_ v: JSONValue?) -> Int? {
        guard case let .number(n)? = v, n.isFinite, n == n.rounded(), abs(n) < 1e15 else { return nil }
        return Int(n)
    }

    private static func string(_ v: JSONValue?) -> String? {
        guard case let .string(s)? = v else { return nil }
        return s
    }

    /// An area's `alsoUnder`: ids of other areas in the file, without repeats; anything else is dropped.
    private static func links(_ v: JSONValue?, of id: String, in ids: Set<String>) -> [String] {
        guard case let .array(list)? = v else { return [] }
        var out: [String] = []
        for x in list {
            if case let .string(p) = x, p != id, ids.contains(p), !out.contains(p) { out.append(p) }
        }
        return out
    }

    /// Lenient: a reminder is on when its key is there with a sensible number.
    private static func reminders(_ v: JSONValue?) -> AreaReminders {
        guard case let .object(o)? = v else { return .none }
        func minutes(_ key: String) -> Int? { integer(o[key]).flatMap { (1...525_600).contains($0) ? $0 : nil } }
        var r = AreaReminders.none
        if let m = minutes("beforeMinutes") { r.before = true; r.beforeMinutes = m }
        if integer(o["atDue"]) == 1 { r.atDue = true }
        if let m = minutes("afterMinutes") { r.after = true; r.afterMinutes = m }
        if let m = integer(o["minute"]), (0..<1440).contains(m) { r.minute = m }
        return r
    }

    /// Lenient: tasks and steps without an id or title are dropped, a due date that is not a date
    /// and a `doneAt` that is not a timestamp are ignored, and a task with no term, or one this
    /// version does not know, is short term.
    private static func tasks(_ v: JSONValue?) -> [AreaTask] {
        guard case let .array(list)? = v else { return [] }
        return list.compactMap { x in
            guard case let .object(o) = x, let id = nonEmptyString(o["id"]), let title = nonEmptyString(o["title"]) else { return nil }
            let due = nonEmptyString(o["due"]).flatMap { CalendarDate.date(from: $0) != nil ? $0 : nil }
            let term = string(o["term"]).flatMap(TaskTerm.init(rawValue:)) ?? .short
            let importance = integer(o["importance"]).flatMap { (0...5).contains($0) ? $0 : nil }
            var steps: [TaskStep] = []
            if case let .array(items)? = o["steps"] {
                steps = items.compactMap { item in
                    guard case let .object(s) = item, let id = nonEmptyString(s["id"]), let title = nonEmptyString(s["title"]) else { return nil }
                    let doneAt = string(s["doneAt"]).flatMap { ExportCodec.date(fromTimestamp: $0) == nil ? nil : $0 }
                    return TaskStep(id: id, title: title, doneAt: doneAt)
                }
            }
            let doneAt = string(o["doneAt"]).flatMap { ExportCodec.date(fromTimestamp: $0) == nil ? nil : $0 }
            return AreaTask(id: id, title: title, due: due, term: term, importance: importance, steps: steps, doneAt: doneAt)
        }
    }

    private static func nonEmptyString(_ v: JSONValue?) -> String? {
        guard let s = string(v), !s.isEmpty else { return nil }
        return s
    }

    /// "YYYY-MM-DD" naming a real Gregorian date.
    public static func isCalendarDate(_ s: String) -> Bool {
        let chars = Array(s.utf8)
        guard chars.count == 10, chars[4] == UInt8(ascii: "-"), chars[7] == UInt8(ascii: "-") else { return false }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] {
            guard chars[i] >= UInt8(ascii: "0"), chars[i] <= UInt8(ascii: "9") else { return false }
        }
        func number(_ range: Range<Int>) -> Int {
            range.reduce(0) { $0 * 10 + Int(chars[$1] - UInt8(ascii: "0")) }
        }
        let year = number(0..<4), month = number(5..<7), day = number(8..<10)
        guard year >= 1, (1...12).contains(month), day >= 1 else { return false }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }
}

/// Any JSON value, decoded with JSONDecoder so booleans and numbers stay distinct.
enum JSONValue: Decodable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? c.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a JSON value")
        }
    }
}
