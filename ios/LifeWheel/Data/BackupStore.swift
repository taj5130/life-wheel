import Foundation
import LifeWheelCore

/// One automatic backup on this iPhone.
struct BackupEntry: Identifiable, Hashable, Sendable {
    let url: URL
    let name: BackupFiles.Name
    /// When it was written.
    let date: Date
    /// How many areas (not counting archived ones) and check-ins it holds; nil when this version
    /// of the app cannot read it.
    let counts: (areas: Int, checkIns: Int)?
    /// Written by a newer version of the app: it holds things this one does not know, and restoring
    /// it here would leave them out.
    let fromNewerApp: Bool

    var id: String { url.lastPathComponent }
    var isReadable: Bool { counts != nil }

    static func == (a: BackupEntry, b: BackupEntry) -> Bool {
        a.url == b.url && a.date == b.date && a.counts?.areas == b.counts?.areas
            && a.counts?.checkIns == b.counts?.checkIns && a.fromNewerApp == b.fromNewerApp
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(url)
        hasher.combine(date)
    }

    /// "Today, 3:12 PM", "Yesterday, 9:41 PM", "Dec 12, 2026 at 8:03 AM".
    var title: String {
        let cal = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(date) { return "Today, " + time }
        if cal.isDateInYesterday(date) { return "Yesterday, " + time }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    /// "16 areas and 5 check-ins"
    var contents: String? {
        guard let counts else { return nil }
        let areas = counts.areas == 1 ? "1 area" : "\(counts.areas) areas"
        let checkIns = counts.checkIns == 1 ? "1 check-in" : "\(counts.checkIns) check-ins"
        return areas + " and " + checkIns
    }
}

/// The automatic backups: a copy of everything, in the export format, for each of the last
/// `BackupFiles.keepDays` days the app was used (file names and rules in `BackupFiles`).
///
/// They are in Documents/Backups, which the Files app shows under On My iPhone › Life Wheel, so
/// they can be reached even when the app cannot open its data.
actor BackupStore {
    static let shared = BackupStore()

    let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
    }

    private func url(_ name: BackupFiles.Name) -> URL {
        directory.appendingPathComponent(name.fileName, isDirectory: false)
    }

    /// Writes `file` as today's backup, unless nothing has changed since it was written. Nothing is
    /// written for an app with no areas and no check-ins: that must never replace a backup.
    /// Returns true if a file was written.
    ///
    /// `atLaunch` is for the save made as the app starts, with what is stored before anything is
    /// changed in the app. If that differs from today's backup, the data changed while the app was
    /// not running (an update or another version of the app changed it), and what it changed may be
    /// a loss: today's backup is then kept as a copy of its own instead of being replaced.
    @discardableResult
    func save(_ file: ExportFile, now: Date = Date(), atLaunch: Bool = false) -> Bool {
        guard !file.areas.isEmpty || !file.checkIns.isEmpty else { return false }
        var name = BackupFiles.daily(now)
        if let existing = try? Data(contentsOf: url(name)), !ExportCodec.reproduces(existing) {
            // Today's backup holds more than this version of the app can write back (a newer
            // version wrote it): leave it alone and keep this version's own beside it.
            name = BackupFiles.second(now)
        }
        if let existing = try? Data(contentsOf: url(name)) {
            if ExportCodec.isUnchanged(file, from: existing) { return false }
            if atLaunch {
                // Not replaced unless it has been kept.
                guard (try? FileManager.default.moveItem(at: url(name), to: url(BackupFiles.copy(.beforeChange, at: now)))) != nil else { return false }
            }
        }
        guard write(file, to: name) else { return false }
        prune()
        return true
    }

    /// Keeps `file` as a copy of its own, taken just before `moment` replaces everything.
    @discardableResult
    func keep(_ file: ExportFile, before moment: BackupFiles.Moment, now: Date = Date()) -> Bool {
        guard !file.areas.isEmpty || !file.checkIns.isEmpty else { return false }
        return write(file, to: BackupFiles.copy(moment, at: now))
    }

    private func write(_ file: ExportFile, to name: BackupFiles.Name) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try ExportCodec.encode(file).write(to: url(name), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func fileNames() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    /// Deletes the backups of all but the latest `BackupFiles.keepDays` days that have one.
    private func prune() {
        for name in BackupFiles.expired(fileNames()) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name, isDirectory: false))
        }
    }

    /// Every backup, newest first.
    func entries() -> [BackupEntry] {
        var out: [BackupEntry] = []
        for fileName in fileNames() {
            guard let name = BackupFiles.parse(fileName) else { continue }
            let url = directory.appendingPathComponent(fileName, isDirectory: false)
            guard let data = try? Data(contentsOf: url) else { continue }
            let modified = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
            if let file = try? ExportCodec.decode(data) {
                out.append(BackupEntry(
                    url: url, name: name,
                    date: ExportCodec.date(fromTimestamp: file.exportedAt) ?? modified ?? .distantPast,
                    counts: (file.areas.filter { $0.archivedAt == nil }.count, file.checkIns.count),
                    fromNewerApp: !ExportCodec.reproduces(data)))
            } else {
                out.append(BackupEntry(url: url, name: name, date: modified ?? .distantPast, counts: nil, fromNewerApp: true))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    /// The contents of a backup.
    func file(_ entry: BackupEntry) throws -> ExportFile {
        try ExportCodec.decode(Data(contentsOf: entry.url))
    }

    /// Deletes every backup ("Erase all data" means all of it).
    func removeAll() {
        for fileName in fileNames() where BackupFiles.parse(fileName) != nil {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName, isDirectory: false))
        }
    }
}
