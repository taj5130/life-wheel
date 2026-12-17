import Foundation
import LifeWheelCore
import Observation
import SwiftUI
import WidgetKit

enum CheckInMode: Hashable {
    case full, quick, focused
}

enum AppTab: Hashable {
    case wheel, checkIn, history, areas
}

struct ToastMessage: Identifiable {
    let id = UUID()
    let text: String
    let undo: (@MainActor () -> Void)?
}

/// App-wide state: the loaded areas and check-ins, navigation, the check-in draft and the Data screen.
@MainActor
@Observable
final class AppModel {
    let backend: any Backend

    private(set) var allAreas: [Area] = []
    /// Sorted by date, then createdAt.
    private(set) var checkIns: [CheckIn] = []
    private(set) var tree = AreaTree([])
    private(set) var hasLoaded = false
    var isLoading = false
    var loadError: String? = nil
    /// Set when the on-device store could not be opened (the app then runs on an empty store in memory).
    private(set) var storeProblem: String? = nil

    var tab: AppTab = .wheel
    /// The way down to the level shown on the Wheel tab, top level first (empty = all areas).
    /// A linked area can be reached through more than one parent, so the route is kept, not just
    /// the area: going back up returns the way you came.
    var wheelRoute: [String] = []
    /// The level shown on the Wheel tab (nil = all areas). Setting it goes back along the route when
    /// the area is on it, one step in when it is under the open level, or else by its own parents.
    var wheelScope: String? {
        get { wheelRoute.last }
        set {
            guard let id = newValue else { wheelRoute = []; return }
            if let i = wheelRoute.firstIndex(of: id) {
                wheelRoute = Array(wheelRoute.prefix(through: i))
            } else if tree.level(wheelRoute.last).contains(where: { $0.id == id }) {
                wheelRoute.append(id)
            } else {
                wheelRoute = tree.path(to: id).map(\.id)
            }
        }
    }
    /// The level shown in History › Trends.
    var trendsScope: String? = nil
    /// A past check-in shown on the wheel (from History), or nil for the latest.
    var viewingId: String? = nil

    var draft: CheckInDraft? = nil
    /// The check-in stepper's step: 0..<tops.count is one top-level area each, tops.count is Review.
    /// Kept here so the step survives tab changes along with the draft.
    var checkInStep = 0
    var checkInMode: CheckInMode? = nil
    /// The draft has unsaved changes.
    var draftDirty = false
    var isSaving = false

    var toast: ToastMessage? = nil
    /// The Data screen (export, import, erase) is open.
    var showData = false
    /// When the last export was written, or nil.
    private(set) var lastExportAt: Date? = nil
    /// A newly added area whose name field should take focus.
    var pendingFocusAreaId: String? = nil
    /// The area whose page is open (`AreaPage`), from any tab.
    var areaPageId: String? = nil
    /// The automatic backups on this iPhone, newest first (see `BackupStore`), as last listed by
    /// `refreshBackups()`: the screens that show them ask for it.
    private(set) var backups: [BackupEntry] = []

    @ObservationIgnored private var started = false
    /// A backup waiting for things to settle (see `scheduleBackup`).
    @ObservationIgnored private var backupTask: Task<Void, Never>? = nil
    /// The latest change to an area's tasks; the next one waits for it (see `changeTasks`).
    @ObservationIgnored private var taskChanges: Task<Void, Never>? = nil

    init(backend: any Backend) {
        self.backend = backend
        let t = UserDefaults.standard.double(forKey: AppConfig.lastExportKey)
        lastExportAt = t > 0 ? Date(timeIntervalSince1970: t) : nil
        if let local = backend as? LocalBackend, local.openFailed {
            storeProblem = "Could not open your saved data. Changes made now will not be kept."
        }
    }

    /// Loads the stored data once, at launch.
    func start() {
        guard !started else { return }
        started = true
        Task {
            await reload()
            if storeProblem == nil {
                await backUpNow(atLaunch: true)
            } else {
                // Only the "could not open" banner needs the list straight away; the Data screen
                // loads it when it is shown.
                await refreshBackups()
            }
        }
        // Leaving the app with a backup still waiting: write it now.
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.backupTask != nil else { return }
                let app = UIApplication.shared
                let id = app.beginBackgroundTask(withName: "Life Wheel backup")
                await self.flushBackup()
                app.endBackgroundTask(id)
            }
        }
    }

    /// Forgets everything shown and loaded (after an import or erase); the caller reloads.
    private func resetState() {
        allAreas = []
        checkIns = []
        tree = AreaTree([])
        hasLoaded = false
        wheelRoute = []
        trendsScope = nil
        viewingId = nil
        draft = nil
        draftDirty = false
        checkInStep = 0
        checkInMode = nil
        pendingFocusAreaId = nil
        toast = nil
    }

    // MARK: - Loading

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await backend.loadAll()
            apply(data)
            loadError = nil
        } catch {
            if !(error is CancellationError) {
                loadError = "Could not load your check-ins. Pull down to try again."
            }
        }
    }

    func apply(_ data: LoadedData) {
        allAreas = data.areas
        checkIns = CheckInOrder.sorted(data.checkIns)
        tree = AreaTree(data.areas)
        hasLoaded = true
        // Due dates move with every "Did it" and every change to an area.
        DueReminders.schedule(for: tree.areas)
        wheelRoute = validRoute(wheelRoute)
        trendsScope = validScope(trendsScope)
        if let v = viewingId, !checkIns.contains(where: { $0.id == v }) { viewingId = nil }
        if let e = draft?.editingId, !checkIns.contains(where: { $0.id == e }) {
            draft = nil
            draftDirty = false
            checkInStep = 0
        }
        if let d = draft, d.editingId == nil {
            if draftDirty {
                followFadingInDraft()
            } else {
                // Untouched: start it again from what was just loaded. In place, so a check-in that
                // is on screen (after "Did it" there) keeps its step and scroll position.
                draft = CheckInDraft.new(tree: tree, base: latest, date: CalendarDate.today(), now: Date())
            }
        }
        publishToWidget()
        scheduleBackup()
    }

    /// Leaves the latest check-ins where the widget reads them, and redraws it when they changed.
    private func publishToWidget() {
        guard !AppConfig.isPreview else { return }
        let last = checkIns.last
        let snapshot = WidgetSnapshot(
            areas: allAreas,
            latest: last,
            previous: last.flatMap { previous(of: $0) },
            checkInCount: checkIns.count
        )
        if snapshot.write() { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// As much of `route` as still leads somewhere: each step under the one before, ending on an
    /// area that has sub-areas.
    private func validRoute(_ route: [String]) -> [String] {
        var out: [String] = []
        for id in route {
            guard tree.level(out.last).contains(where: { $0.id == id }) else { break }
            out.append(id)
        }
        while let last = out.last, !tree.hasKids(last) { out.removeLast() }
        return out
    }

    /// The nearest level at or above `scope` that still exists and has sub-areas.
    private func validScope(_ scope: String?) -> String? {
        var current = scope
        var i = 0
        while let id = current, i < 40 {
            if tree.byId[id] != nil && tree.hasKids(id) { return id }
            current = allAreas.first(where: { $0.id == id })?.parentId
            i += 1
        }
        return nil
    }

    // MARK: - Wheel state

    var latest: CheckIn? { checkIns.last }

    var viewing: CheckIn? {
        guard let id = viewingId else { return nil }
        return checkIns.first { $0.id == id }
    }

    /// The Wheel previews the unsaved draft when there is one and no past check-in is selected.
    var isPreviewingDraft: Bool { viewing == nil && draftDirty && draft != nil }

    var draftCheckIn: CheckIn? { draft?.asCheckIn(tree: tree) }

    /// What the draft compares with: the check-in before the one it edits, or the latest.
    var draftPrevious: CheckIn? {
        if let e = draft?.editingId { return CheckInOrder.previous(of: e, in: checkIns) }
        return latest
    }

    /// The stretch of time the wheel shows (Right now, Last month, Last year).
    var wheelFrame: TimeFrame = .now

    /// Whether the wheel shows a time frame (not a past check-in or the unsaved draft).
    var showsFrame: Bool { viewing == nil && !isPreviewingDraft }

    var wheelCheckIn: CheckIn? {
        if let v = viewing { return v }
        if isPreviewingDraft { return draftCheckIn }
        return tree.framed(wheelFrame, checkIns: checkIns, today: CalendarDate.today())
    }

    var wheelPrevious: CheckIn? {
        if let v = viewing { return CheckInOrder.previous(of: v.id, in: checkIns) }
        if isPreviewingDraft { return draftPrevious }
        // Changes are from one check-in to the one before; a month or year has no single "before".
        guard wheelFrame == .now, let l = latest else { return nil }
        return CheckInOrder.previous(of: l.id, in: checkIns)
    }

    func previous(of checkIn: CheckIn) -> CheckIn? {
        CheckInOrder.previous(of: checkIn.id, in: checkIns)
    }

    var daysSinceLast: Int? {
        guard let l = latest else { return nil }
        return CalendarDate.daysBetween(l.date, CalendarDate.today())
    }

    /// Time-adaptive suggestion: quick for recent, focused for moderate gaps, full for long gaps.
    var suggestedMode: CheckInMode {
        guard let days = daysSinceLast else { return .full }
        if days <= 2 { return .quick }
        if days <= 6 {
            if !focusTops.isEmpty && focusTops.count < tree.tops.count { return .focused }
        }
        return .full
    }

    /// Top-level areas that contain hot or warm focus items.
    var focusTops: [Area] {
        guard let c = latest else { return [] }
        let rows = tree.focus(c, wheelPrevious)
        let needsWork = Set(rows.filter { $0.hot || $0.warm }.map(\.branchId))
        return tree.tops.filter { needsWork.contains($0.id) }
    }

    func showOnWheel(_ checkIn: CheckIn) {
        viewingId = checkIn.id == latest?.id ? nil : checkIn.id
        tab = .wheel
    }

    // MARK: - Draft

    func ensureDraft() {
        guard draft == nil, hasLoaded else { return }
        draft = CheckInDraft.new(tree: tree, base: latest, date: CalendarDate.today(), now: Date())
        draftDirty = false
    }

    func updateDraft(_ change: (inout CheckInDraft) -> Void) {
        ensureDraft()
        guard var d = draft else { return }
        change(&d)
        // A change of date moves the moment areas that fade are recorded at.
        d.followFading(tree: tree, now: Date())
        draft = d
        draftDirty = true
    }

    /// A new check-in records each area that fades as it stands, so its draft follows "Did it" and
    /// the passing of time. Not a change the user made: the draft stays as clean as it was.
    func followFadingInDraft() {
        guard var d = draft else { return }
        d.followFading(tree: tree, now: Date())
        if d != draft { draft = d }
    }

    func startEditing(_ checkIn: CheckIn) {
        draft = CheckInDraft.editing(tree: tree, checkIn: checkIn)
        draftDirty = false
        checkInStep = 0
        checkInMode = .full
        tab = .checkIn
    }

    func discardDraft() {
        draft = nil
        draftDirty = false
        checkInStep = 0
        checkInMode = nil
        ensureDraft()
    }

    func saveDraft() async {
        followFadingInDraft()
        guard let d = draft, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let id = try await backend.saveCheckIn(
                id: d.editingId,
                date: d.date,
                reflection: d.reflection.trimmingCharacters(in: .whitespacesAndNewlines),
                items: d.saveItems(tree: tree)
            )
            draft = nil
            draftDirty = false
            checkInStep = 0
            checkInMode = nil
            await reload()
            viewingId = id == latest?.id ? nil : id
            tab = .wheel
            showToast(d.editingId == nil ? "Check-in saved" : "Check-in updated")
        } catch {
            showToast("Could not save. Try again.")
        }
    }

    // MARK: - History

    func deleteCheckIn(_ checkIn: CheckIn) async {
        do {
            let record = try await backend.deleteCheckIn(id: checkIn.id)
            if draft?.editingId == checkIn.id {
                draft = nil
                draftDirty = false
                checkInStep = 0
            }
            await reload()
            if let record {
                showToast("Check-in from \(CalendarDate.display(checkIn.date)) deleted") { [weak self] in
                    Task { await self?.restoreCheckIn(record) }
                }
            }
        } catch {
            showToast("Could not delete. Try again.")
        }
    }

    /// Undo a delete: put back the same record (same id, createdAt and items).
    private func restoreCheckIn(_ record: ExportCheckIn) async {
        do {
            try await backend.restoreCheckIn(record)
            await reload()
        } catch {
            showToast("Could not restore the check-in.")
        }
    }

    // MARK: - Areas

    func createStarterAreas() async {
        do {
            for (i, node) in StarterAreas.tree.enumerated() {
                let top = try await backend.addArea(name: node.name, parentId: nil, sortOrder: i, defaultImportance: node.importance)
                for (j, kid) in node.children.enumerated() {
                    _ = try await backend.addArea(name: kid.name, parentId: top.id, sortOrder: j, defaultImportance: kid.importance)
                }
            }
        } catch {
            showToast("Could not add all the suggested areas. Try again.")
        }
        await reload()
    }

    func addArea(parentId: String?) async {
        let siblings = allAreas.filter { $0.parentId == parentId }
        let sortOrder = (siblings.map(\.sortOrder).max() ?? -1) + 1
        do {
            let area = try await backend.addArea(
                name: parentId == nil ? "New area" : "New sub-area",
                parentId: parentId,
                sortOrder: sortOrder,
                defaultImportance: 3
            )
            pendingFocusAreaId = area.id
            await reload()
        } catch {
            showToast(parentId == nil ? "Could not add an area." : "Could not add a sub-area.")
        }
    }

    func renameArea(_ area: Area, to newName: String) async {
        let name = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !name.isEmpty, name != area.name else { return }
        do {
            try await backend.renameArea(id: area.id, name: name)
            await reload()
        } catch {
            showToast("Could not save that change.")
            await reload()
        }
    }

    /// Move an area up (-1) or down (+1) among its siblings by swapping sort orders.
    func moveArea(_ area: Area, by offset: Int) async {
        // Its own siblings only: an area linked in from elsewhere keeps the order of its own parent.
        let siblings = tree.level(tree.parentOf(area)?.id).filter { $0.parentId == area.parentId }
        guard let i = siblings.firstIndex(where: { $0.id == area.id }) else { return }
        let j = i + offset
        guard siblings.indices.contains(j) else { return }
        let other = siblings[j]
        var mine = other.sortOrder
        var theirs = area.sortOrder
        if mine == theirs {
            // Equal sort orders (ordered by name): separate them.
            mine = offset < 0 ? other.sortOrder - 1 : other.sortOrder + 1
            theirs = other.sortOrder
        }
        do {
            try await backend.setSortOrder(id: area.id, sortOrder: mine)
            try await backend.setSortOrder(id: other.id, sortOrder: theirs)
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    /// Reorder siblings under `parentId` to match the given id order (from drag-and-drop).
    func reorderAreas(parentId: String?, orderedIds: [String]) async {
        do {
            for (i, id) in orderedIds.enumerated() {
                try await backend.setSortOrder(id: id, sortOrder: i)
            }
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    // MARK: Fading areas

    /// Bottom-level areas that fade, in tree order.
    var fadingAreas: [Area] {
        tree.areas.filter { $0.kind == .fading && !tree.hasKids($0.id) }
            .sorted { a, b in
                // Most worn off first: what needs doing.
                (Fading.now(a) ?? -1) < (Fading.now(b) ?? -1)
            }
    }

    func setKind(_ area: Area, _ kind: AreaKind, everyDays: Int? = nil) async {
        do {
            try await backend.setKind(id: area.id, kind: kind, everyDays: everyDays ?? Int(area.everyDays))
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    /// The time of day a fading area is due by (minutes after midnight), or nil for none.
    func setDueMinute(_ area: Area, _ minute: Int?) async {
        do {
            try await backend.setDueMinute(id: area.id, minute: minute)
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    /// How many days after it is due a fading area takes to reach 0, or nil for its period.
    func setFadeDays(_ area: Area, _ days: Int?) async {
        do {
            try await backend.setFadeDays(id: area.id, days: days)
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    /// What a 10 looks like for the area. Saved quietly: it is typed, so there is no reload flash
    /// worth a toast unless it fails.
    func setTen(_ area: Area, _ text: String) async {
        let text = Area.cleanTen(text)
        guard text != (tree.byId[area.id]?.ten ?? area.ten) else { return }
        do {
            try await backend.setTen(id: area.id, text: text)
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    /// Which notifications a fading or practice area sends around its due date.
    func setReminders(_ area: Area, _ reminders: AreaReminders) async {
        do {
            try await backend.setReminders(id: area.id, reminders: reminders)
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
    }

    /// "Did it": now it is at 10 again.
    func markDone(_ area: Area) async {
        let before = area.doneAt.map { ExportCodec.timestamp($0) }
        do {
            try await backend.setDoneAt(id: area.id, doneAt: before + [Records.now()])
            await reload()
            showToast(area.kind == .practice ? "Practised \(area.name): keeping up is at 10" : "\(area.name) is at 10") { [weak self] in
                Task {
                    try? await self?.backend.setDoneAt(id: area.id, doneAt: before)
                    await self?.reload()
                }
            }
        } catch {
            showToast("Could not save that.")
        }
    }

    // MARK: Tasks

    /// Ranked tasks for the focus list at the wheel's level.
    func taskRows(_ checkIn: CheckIn?, scope: String?) -> [TaskRow] {
        tree.taskRows(checkIn, scope: scope, today: CalendarDate.today())
    }

    /// The medium- and long-term tasks at the wheel's level that are not ranked yet.
    func waitingTaskRows(_ checkIn: CheckIn?, scope: String?) -> [TaskRow] {
        tree.waitingTaskRows(checkIn, scope: scope, today: CalendarDate.today())
    }

    private func saveTasks(_ area: Area, _ tasks: [AreaTask]) async throws {
        try await backend.setTasks(id: area.id, tasks: tasks)
        await reload()
    }

    /// Changes an area's tasks: `change` gets them all (the done ones too) as they are when its
    /// turn comes and returns what they should be (nil to leave them). Changes run one after
    /// another, each on what the one before saved: two quick ticks would otherwise start from the
    /// same list, and the second would undo the first. Returns the tasks as they were, or nil if
    /// nothing was changed or it could not be saved (then `failure` is shown).
    @discardableResult
    private func changeTasks(of area: Area, failure: String, _ change: @escaping ([AreaTask]) -> [AreaTask]?) async -> [AreaTask]? {
        let earlier = taskChanges
        let work = Task { [weak self] () -> [AreaTask]? in
            await earlier?.value
            guard let self else { return nil }
            let before = self.tree.byId[area.id]?.allTasks ?? area.allTasks
            guard let after = change(before), after != before else { return nil }
            do {
                try await self.saveTasks(area, after)
                return before
            } catch {
                self.showToast(failure)
                return nil
            }
        }
        taskChanges = Task { _ = await work.value }
        return await work.value
    }

    /// Adds a task to do. False if it has no name or could not be saved.
    @discardableResult
    func addTask(to area: Area, title: String, due: String?, term: TaskTerm = .short, importance: Int? = nil) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        let task = AreaTask(id: Records.newId(), title: title, due: due, term: term, importance: importance)
        return await changeTasks(of: area, failure: "Could not save that task.") { $0 + [task] } != nil
    }

    /// Changes one task (its name, due date, term or steps), as it is when the change's turn comes.
    func changeTask(_ id: String, in area: Area, _ change: @escaping (inout AreaTask) -> Void) async {
        await changeTasks(of: area, failure: "Could not save that change.") { tasks in
            guard let i = tasks.firstIndex(where: { $0.id == id }) else { return nil }
            var tasks = tasks
            change(&tasks[i])
            return tasks
        }
    }

    /// Ticks a task off: it moves to the area's done list, with undo.
    func completeTask(_ task: AreaTask, in area: Area) async {
        let at = Records.now()
        let before = await changeTasks(of: area, failure: "Could not save that.") { tasks in
            guard let i = tasks.firstIndex(where: { $0.id == task.id }), !tasks[i].done else { return nil }
            var tasks = tasks
            tasks[i].doneAt = at
            return tasks
        }
        guard let was = before?.first(where: { $0.id == task.id }) else { return }
        showToast("Done: \(was.title)") { [weak self] in
            Task { await self?.reopenTask(task, in: area) }
        }
    }

    /// Puts a task that was ticked off back among the ones to do, where it was.
    func reopenTask(_ task: AreaTask, in area: Area) async {
        await changeTask(task.id, in: area) { $0.doneAt = nil }
    }

    /// Removes a task for good, whether it is to do or done, with undo.
    func deleteTask(_ task: AreaTask, in area: Area) async {
        let before = await changeTasks(of: area, failure: "Could not save that.") { tasks in
            tasks.filter { $0.id != task.id }
        }
        guard let before, let index = before.firstIndex(where: { $0.id == task.id }) else { return }
        let removed = before[index]
        showToast("Deleted: \(removed.title)") { [weak self] in
            Task {
                // Back where it was, without touching what has changed since.
                await self?.changeTasks(of: area, failure: "Could not bring that back.") { tasks in
                    guard !tasks.contains(where: { $0.id == removed.id }) else { return nil }
                    var tasks = tasks
                    tasks.insert(removed, at: min(index, tasks.count))
                    return tasks
                }
            }
        }
    }

    /// Adds a smaller step to a task, at the end.
    func addStep(to task: AreaTask, in area: Area, title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let step = TaskStep(id: Records.newId(), title: title)
        await changeTask(task.id, in: area) { $0.steps.append(step) }
    }

    /// Ticks a step of a task, or unticks it. With `announce` (the focus list, where the next
    /// step takes its place at once) a tick is shown with undo.
    func setStep(_ step: TaskStep, done: Bool, of task: AreaTask, in area: Area, announce: Bool = false) async {
        let at = done ? Records.now() : nil
        let before = await changeTasks(of: area, failure: "Could not save that.") { tasks in
            guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return nil }
            var tasks = tasks
            tasks[i].setStep(step.id, doneAt: at)
            return tasks
        }
        guard before != nil, announce, done else { return }
        showToast("Done: \(step.title)") { [weak self] in
            Task { await self?.setStep(step, done: false, of: task, in: area) }
        }
    }

    /// Takes a step out of a task, with undo.
    func removeStep(_ step: TaskStep, of task: AreaTask, in area: Area) async {
        let before = await changeTasks(of: area, failure: "Could not save that change.") { tasks in
            guard let i = tasks.firstIndex(where: { $0.id == task.id }) else { return nil }
            var tasks = tasks
            tasks[i].steps.removeAll { $0.id == step.id }
            return tasks
        }
        guard let was = before?.first(where: { $0.id == task.id }),
              let index = was.steps.firstIndex(where: { $0.id == step.id }) else { return }
        let removed = was.steps[index]
        showToast("Removed: \(removed.title)") { [weak self] in
            Task {
                await self?.changeTask(task.id, in: area) { t in
                    guard !t.steps.contains(where: { $0.id == removed.id }) else { return }
                    t.steps.insert(removed, at: min(index, t.steps.count))
                }
            }
        }
    }

    /// Whether `area` can move under `parentId`: not into itself or anything inside it.
    func canMove(_ area: Area, under parentId: String?) -> Bool {
        guard let parentId else { return true }
        return parentId != area.id && !tree.descendants(of: area.id).contains { $0.id == parentId }
    }

    /// Moves `area`, with everything under it, to `parentId` (nil: the top level) at `index` among
    /// its new siblings. A link to the new parent is dropped, since it is now there for real.
    func moveArea(_ area: Area, to parentId: String?, at index: Int, undoable: Bool = true) async {
        guard canMove(area, under: parentId) else { return }
        let from = (parentId: area.parentId, sortOrder: area.sortOrder)
        let changesParent = area.parentId != parentId
        var ids = tree.level(parentId).filter { $0.parentId == parentId && $0.id != area.id }.map(\.id)
        ids.insert(area.id, at: max(0, min(index, ids.count)))
        do {
            if changesParent {
                try await backend.setParent(id: area.id, parentId: parentId)
                if let p = parentId, area.alsoUnder.contains(p) {
                    try await backend.setAlsoUnder(id: area.id, parentIds: area.alsoUnder.filter { $0 != p })
                }
            }
            for (i, id) in ids.enumerated() {
                try await backend.setSortOrder(id: id, sortOrder: i)
            }
        } catch {
            showToast("Could not save that change.")
        }
        await reload()
        guard changesParent, undoable else { return }
        let place = parentId.flatMap { tree.byId[$0]?.name }.map { "into \($0)" } ?? "to the top level"
        showToast("Moved \(area.name) \(place)") { [weak self] in
            Task { await self?.undoMove(area, to: from.parentId, sortOrder: from.sortOrder) }
        }
    }

    private func undoMove(_ area: Area, to parentId: String?, sortOrder: Int) async {
        do {
            try await backend.setParent(id: area.id, parentId: parentId)
            try await backend.setSortOrder(id: area.id, sortOrder: sortOrder)
            if area.alsoUnder != (tree.byId[area.id]?.alsoUnder ?? []) {
                try await backend.setAlsoUnder(id: area.id, parentIds: area.alsoUnder)
            }
        } catch {
            showToast("Could not undo.")
        }
        await reload()
    }

    /// Show `area` under `parent` as well as under its own parent, or stop (`on: false`).
    func link(_ area: Area, under parent: Area, on: Bool) async {
        var ids = area.alsoUnder.filter { $0 != parent.id }
        if on { ids.append(parent.id) }
        do {
            try await backend.setAlsoUnder(id: area.id, parentIds: ids)
            await reload()
            if !on {
                showToast("\(area.name) is no longer under \(parent.name)") { [weak self] in
                    Task { await self?.link(area, under: parent, on: true) }
                }
            }
        } catch {
            showToast("Could not save that change.")
            await reload()
        }
    }

    func removeArea(_ area: Area) async {
        do {
            let ids = try await backend.archiveArea(id: area.id)
            await reload()
            showToast("Removed \(area.name)") { [weak self] in
                Task { await self?.restoreAreas(ids, name: area.name) }
            }
        } catch {
            showToast("Could not remove. Try again.")
        }
    }

    /// Undo a remove: clear archivedAt on exactly the areas that were archived.
    private func restoreAreas(_ ids: [String], name: String) async {
        do {
            try await backend.unarchiveAreas(ids: ids)
        } catch {
            showToast("Could not restore \(name).")
        }
        await reload()
    }

    // MARK: - Data screen (spec section 2.1)

    /// Everything stored, as the export file's bytes.
    func exportData() async -> Data? {
        do {
            let file = try await backend.exportAll()
            return ExportCodec.encode(file)
        } catch {
            showToast("Could not export. Try again.")
            return nil
        }
    }

    /// Called when the export file has been written.
    func exportFinished() {
        let now = Date()
        lastExportAt = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: AppConfig.lastExportKey)
        showToast("Data exported")
    }

    /// Replaces everything stored with a validated import file. Returns false on failure.
    func importData(_ file: ExportFile) async -> Bool {
        await keepCopy(before: .beforeImport)
        do {
            try await backend.replaceAll(with: file)
        } catch {
            showToast("Could not import. Nothing was changed.")
            return false
        }
        resetState()
        tab = .wheel
        await reload()
        showToast("Data imported")
        return true
    }

    /// Deletes every area and check-in, and the automatic backups of them.
    func eraseAll() async -> Bool {
        do {
            try await backend.eraseAll()
        } catch {
            showToast("Could not erase. Try again.")
            return false
        }
        backupTask?.cancel()
        backupTask = nil
        if backend is LocalBackend {
            // "All data" is all of it: the backups, and any store set aside as unreadable.
            await BackupStore.shared.removeAll()
            LocalStore.removeSetAside()
            backups = []
        }
        resetState()
        tab = .wheel
        await reload()
        showToast("All data erased")
        return true
    }

    // MARK: - Automatic backups

    /// Backups are kept of the on-device store only, and never while it could not be opened: an
    /// empty or half-read store must not replace a good backup.
    var keepsBackups: Bool { backend is LocalBackend && storeProblem == nil }

    /// The saved data could not be opened and there is a backup to start again from
    /// (`startAgain(from:)`). Not offered with iCloud sync, where iCloud holds the other copy.
    var backupToStartAgainFrom: BackupEntry? {
        guard let local = backend as? LocalBackend, local.openFailed, !local.wantsCloudKit else { return nil }
        return backups.first(where: \.isReadable)
    }

    func refreshBackups() async {
        guard backend is LocalBackend else { return }
        let list = await BackupStore.shared.entries()
        if list != backups { backups = list }
    }

    /// Something was loaded: back it up shortly, once a run of changes has settled.
    private func scheduleBackup() {
        guard keepsBackups else { return }
        backupTask?.cancel()
        backupTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.backupTask = nil
            await self.backUpNow()
        }
    }

    private func flushBackup() async {
        guard backupTask != nil else { return }
        backupTask?.cancel()
        backupTask = nil
        await backUpNow()
    }

    /// Writes today's backup if anything has changed since it was written. `atLaunch` is for the
    /// one made as the app starts (see `BackupStore.save`); with iCloud sync, changes from other
    /// devices arrive while the app is not running, so nothing is read into them.
    func backUpNow(atLaunch: Bool = false) async {
        guard keepsBackups, let file = try? await backend.exportAll() else { return }
        await BackupStore.shared.save(file, atLaunch: atLaunch && backend.storage == .device)
    }

    /// Keeps what is stored now as a backup of its own, just before all of it is replaced.
    private func keepCopy(before moment: BackupFiles.Moment) async {
        guard keepsBackups, let file = try? await backend.exportAll() else { return }
        await BackupStore.shared.keep(file, before: moment)
    }

    /// Replaces everything stored with a backup. Returns false on failure.
    func restoreBackup(_ entry: BackupEntry) async -> Bool {
        guard let file = try? await BackupStore.shared.file(entry) else {
            showToast("Could not read that backup. Nothing was changed.")
            return false
        }
        await keepCopy(before: .beforeRestore)
        do {
            try await backend.replaceAll(with: file)
        } catch {
            showToast("Could not restore. Nothing was changed.")
            return false
        }
        resetState()
        tab = .wheel
        await reload()
        await refreshBackups()
        showToast("Backup restored")
        return true
    }

    /// When the saved data could not be opened: sets it aside (it is not deleted), starts a new
    /// store and fills it from a backup. Returns false, with nothing changed, on failure.
    func startAgain(from entry: BackupEntry) async -> Bool {
        guard let local = backend as? LocalBackend, local.openFailed,
              let file = try? await BackupStore.shared.file(entry) else {
            showToast("Could not read that backup. Nothing was changed.")
            return false
        }
        guard local.startAfresh() else {
            showToast("Could not start again. Nothing was changed.")
            return false
        }
        storeProblem = nil
        do {
            try await backend.replaceAll(with: file)
        } catch {
            showToast("Started again, but the backup could not be restored. Try it from Data.")
        }
        resetState()
        tab = .wheel
        await reload()
        await refreshBackups()
        if !tree.areas.isEmpty || !checkIns.isEmpty { showToast("Backup restored") }
        return true
    }

    // MARK: - Toast

    func showToast(_ text: String, undo: (@MainActor () -> Void)? = nil) {
        toast = ToastMessage(text: text, undo: undo)
    }
}

extension AppModel {
    /// A model on the seeded demo data, for SwiftUI previews.
    static func preview(tab: AppTab = .wheel) -> AppModel {
        let model = AppModel(backend: DemoBackend())
        model.apply(DemoBackend.seed())
        model.tab = tab
        return model
    }
}
