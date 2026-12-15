import Foundation

/// The names of the automatic backup files, and which of them to keep. (The app reads and writes
/// the files; see `BackupStore` there.)
///
/// Each day the app is used has one backup, replaced as the data changes:
/// "life-wheel-2026-12-14.json", the same name and contents as a manual export. A copy kept at a
/// moment (see `Moment`) adds the time and what it was for:
/// "life-wheel-2026-12-14-153012-before-import.json". A day's backup that this version of the app
/// could not write back unchanged (it was written by a newer one, see `ExportCodec.reproduces`) is
/// left alone, and the day gets a second file: "life-wheel-2026-12-14-2.json".
public enum BackupFiles {
    /// How many days of backups are kept (days that have one, not calendar days).
    public static let keepDays = 14

    /// Why a copy was kept beside the day's own backup.
    public enum Moment: String, CaseIterable, Sendable {
        /// What was stored just before an import replaced everything.
        case beforeImport = "before-import"
        /// What was stored just before a backup was restored.
        case beforeRestore = "before-restore"
        /// The day's backup as it was when the app started and found something else stored: the
        /// data changed while the app was not running (an update or another version of the app
        /// changed it), so that backup was kept instead of being replaced.
        case beforeChange = "before-change"

        public var title: String {
            switch self {
            case .beforeImport: "Before an import"
            case .beforeRestore: "Before a restore"
            case .beforeChange: "Before an unexpected change"
            }
        }
    }

    public struct Name: Hashable, Sendable {
        /// "2026-12-14"
        public var day: String
        /// What follows the day, without its dash: "" for the day's own backup, "2" for its second
        /// file, "153012-before-import" for a copy taken at a moment.
        public var suffix: String

        public init(day: String, suffix: String = "") {
            self.day = day
            self.suffix = suffix
        }

        public var fileName: String {
            "life-wheel-" + day + (suffix.isEmpty ? "" : "-" + suffix) + ".json"
        }

        /// What a copy taken at a moment was for; nil for a day's own backup.
        public var moment: Moment? {
            let parts = suffix.split(separator: "-", maxSplits: 1)
            guard parts.count == 2, parts[0].count == 6, parts[0].allSatisfy(\.isNumber) else { return nil }
            return Moment(rawValue: String(parts[1]))
        }
    }

    /// The day's own backup for `date`.
    public static func daily(_ date: Date = Date(), calendar: Calendar = .current) -> Name {
        Name(day: CalendarDate.string(from: date, calendar: calendar))
    }

    /// The day's second file, for when its own backup must be left alone.
    public static func second(_ date: Date = Date(), calendar: Calendar = .current) -> Name {
        Name(day: CalendarDate.string(from: date, calendar: calendar), suffix: "2")
    }

    /// A copy kept at `date` for `moment`.
    public static func copy(_ moment: Moment, at date: Date = Date(), calendar: Calendar = .current) -> Name {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let time = String(format: "%02ld%02ld%02ld", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        return Name(day: CalendarDate.string(from: date, calendar: calendar), suffix: time + "-" + moment.rawValue)
    }

    /// The parts of a backup's file name; nil for any other file.
    public static func parse(_ fileName: String) -> Name? {
        let prefix = "life-wheel-", ext = ".json"
        guard fileName.hasPrefix(prefix), fileName.hasSuffix(ext) else { return nil }
        let middle = fileName.dropFirst(prefix.count).dropLast(ext.count)
        guard middle.count >= 10 else { return nil }
        let day = String(middle.prefix(10))
        let digits = day.split(separator: "-", omittingEmptySubsequences: false)
        guard digits.count == 3, digits.map(\.count) == [4, 2, 2], digits.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              CalendarDate.date(from: day) != nil else { return nil }
        let rest = middle.dropFirst(10)
        if rest.isEmpty { return Name(day: day) }
        guard rest.hasPrefix("-"), rest.count > 1 else { return nil }
        let suffix = rest.dropFirst()
        guard suffix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return Name(day: day, suffix: String(suffix))
    }

    /// The files to delete so that only the latest `keepDays` days with a backup remain. Files that
    /// are not backups are never listed.
    public static func expired(_ fileNames: [String], keepDays: Int = keepDays) -> [String] {
        let named = fileNames.compactMap { f in parse(f).map { (file: f, day: $0.day) } }
        let kept = Set(Set(named.map(\.day)).sorted(by: >).prefix(max(0, keepDays)))
        return named.filter { !kept.contains($0.day) }.map(\.file)
    }
}

public extension ExportCodec {
    /// Whether this version of the app would write `data` back exactly as it is. False for a file
    /// that holds something it does not know (one written by a newer version), and for anything
    /// that is not an export.
    static func reproduces(_ data: Data) -> Bool {
        guard let file = try? decode(data) else { return false }
        return encode(file) == data
    }

    /// Whether `data` is `file` as it would be written now, whatever the time it says it was
    /// exported: nothing has changed since `data` was written.
    static func isUnchanged(_ file: ExportFile, from data: Data) -> Bool {
        guard let before = try? decode(data) else { return false }
        var same = file
        same.exportedAt = before.exportedAt
        return encode(same) == data
    }
}
