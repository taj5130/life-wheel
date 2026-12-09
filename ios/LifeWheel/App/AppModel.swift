import Foundation
import LifeWheelCore
import Observation
import SwiftUI

enum AppTab: Hashable {
    case wheel, checkIn, history, areas
}

enum AuthState: Equatable {
    case loading
    case signedOut
    case signedIn(AuthUser)
}

struct ToastMessage: Identifiable {
    let id = UUID()
    let text: String
    let undo: (@MainActor () -> Void)?
}

/// App-wide state: auth, the loaded areas and check-ins, navigation and the check-in draft.
@MainActor
@Observable
final class AppModel {
    let backend: any Backend

    var auth: AuthState = .loading
    private(set) var allAreas: [Area] = []
    /// Sorted by date, then createdAt.
    private(set) var checkIns: [CheckIn] = []
    private(set) var tree = AreaTree([])
    private(set) var hasLoaded = false
    var isLoading = false
    var loadError: String?

    var tab: AppTab = .wheel
    /// The level shown on the Wheel tab (nil = all areas).
    var wheelScope: String?
    /// The level shown in History › Trends.
    var trendsScope: String?
    /// A past check-in shown on the wheel (from History), or nil for the latest.
    var viewingId: String?

    var draft: CheckInDraft?
    /// The draft has unsaved changes.
    var draftDirty = false
    var isSaving = false

    var toast: ToastMessage?
    var showAccount = false
    /// Set after a password-reset link signs the person in.
    var needsNewPassword = false
    /// A newly added area whose name field should take focus.
    var pendingFocusAreaId: String?

    @ObservationIgnored private var authTask: Task<Void, Never>?
    private let resetFlagKey = "lifewheel.passwordResetRequestedAt"

    init(backend: any Backend) {
        self.backend = backend
    }

    // MARK: - Auth

    func start() {
        guard authTask == nil else { return }
        let updates = backend.authUpdates()
        authTask = Task { [weak self] in
            for await user in updates {
                guard let self else { return }
                await self.applyAuth(user)
            }
        }
    }

    private func applyAuth(_ user: AuthUser?) async {
        guard let user else {
            if auth != .signedOut { clearData() }
            auth = .signedOut
            return
        }
        let sameUser: Bool
        if case let .signedIn(current) = auth, current.id == user.id { sameUser = true } else { sameUser = false }
        auth = .signedIn(user)
        if !sameUser {
            clearData()
            await reload()
        }
    }

    private func clearData() {
        allAreas = []
        checkIns = []
        tree = AreaTree([])
        hasLoaded = false
        wheelScope = nil
        trendsScope = nil
        viewingId = nil
        draft = nil
        draftDirty = false
        tab = .wheel
        showAccount = false
    }

    var currentUser: AuthUser? {
        if case let .signedIn(user) = auth { return user }
        return nil
    }

    func handleOpenURL(_ url: URL) async {
        guard url.scheme == "lifewheel" else { return }
        do {
            try await backend.handleOpenURL(url)
            let isRecovery = url.absoluteString.contains("type=recovery") || resetRequestedRecently
            if isRecovery {
                UserDefaults.standard.removeObject(forKey: resetFlagKey)
                needsNewPassword = true
            }
        } catch {
            showToast("That link didn't work. It may have expired, so try again.")
        }
    }

    /// Remember that a reset email was sent: with the PKCE flow the link itself does not say
    /// it is a recovery link, so the next auth callback within two hours asks for a new password.
    func noteResetRequested() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: resetFlagKey)
    }

    private var resetRequestedRecently: Bool {
        let t = UserDefaults.standard.double(forKey: resetFlagKey)
        return t > 0 && Date().timeIntervalSince1970 - t < 2 * 60 * 60
    }

    func signOut() async {
        do { try await backend.signOut() } catch { showToast("Could not sign out. Try again.") }
    }

    func deleteAccount() async -> Bool {
        do {
            try await backend.deleteAccount()
            return true
        } catch {
            showToast("Could not delete your account. Try again.")
            return false
        }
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
        wheelScope = validScope(wheelScope)
        trendsScope = validScope(trendsScope)
        if let v = viewingId, !checkIns.contains(where: { $0.id == v }) { viewingId = nil }
        if let e = draft?.editingId, !checkIns.contains(where: { $0.id == e }) {
            draft = nil
            draftDirty = false
        }
        if !draftDirty && draft?.editingId == nil { draft = nil }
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

    var wheelCheckIn: CheckIn? {
        if let v = viewing { return v }
        if isPreviewingDraft { return draftCheckIn }
        return latest
    }

    var wheelPrevious: CheckIn? {
        if let v = viewing { return CheckInOrder.previous(of: v.id, in: checkIns) }
        if isPreviewingDraft { return draftPrevious }
        guard let l = latest else { return nil }
        return CheckInOrder.previous(of: l.id, in: checkIns)
    }

    func previous(of checkIn: CheckIn) -> CheckIn? {
        CheckInOrder.previous(of: checkIn.id, in: checkIns)
    }

    var daysSinceLast: Int? {
        guard let l = latest else { return nil }
        return CalendarDate.daysBetween(l.date, CalendarDate.today())
    }

    func showOnWheel(_ checkIn: CheckIn) {
        viewingId = checkIn.id == latest?.id ? nil : checkIn.id
        tab = .wheel
    }

    // MARK: - Draft

    func ensureDraft() {
        guard draft == nil, hasLoaded else { return }
        draft = CheckInDraft.new(tree: tree, base: latest, date: CalendarDate.today())
        draftDirty = false
    }

    func updateDraft(_ change: (inout CheckInDraft) -> Void) {
        ensureDraft()
        guard var d = draft else { return }
        change(&d)
        draft = d
        draftDirty = true
    }

    func startEditing(_ checkIn: CheckIn) {
        draft = CheckInDraft.editing(tree: tree, checkIn: checkIn)
        draftDirty = false
        tab = .checkIn
    }

    func discardDraft() {
        draft = nil
        draftDirty = false
        ensureDraft()
    }

    func saveDraft() async {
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
            try await backend.deleteCheckIn(id: checkIn.id)
            if draft?.editingId == checkIn.id {
                draft = nil
                draftDirty = false
            }
            await reload()
            showToast("Check-in from \(CalendarDate.display(checkIn.date)) deleted") { [weak self] in
                Task { await self?.restoreCheckIn(checkIn) }
            }
        } catch {
            showToast("Could not delete. Try again.")
        }
    }

    /// Undo a delete: re-save the check-in through save_check_in with its old values.
    private func restoreCheckIn(_ checkIn: CheckIn) async {
        do {
            _ = try await backend.saveCheckIn(
                id: nil,
                date: checkIn.date,
                reflection: checkIn.reflection,
                items: checkIn.saveItems(knownAreaIds: Set(allAreas.map(\.id)))
            )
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
        let siblings = tree.level(tree.parentOf(area)?.id)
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

    func removeArea(_ area: Area) async {
        do {
            try await backend.setArchived(id: area.id, archived: true)
            await reload()
            showToast("Removed \(area.name)") { [weak self] in
                Task { await self?.restoreArea(area) }
            }
        } catch {
            showToast("Could not remove. Try again.")
        }
    }

    private func restoreArea(_ area: Area) async {
        do {
            try await backend.setArchived(id: area.id, archived: false)
        } catch {
            showToast("Could not restore \(area.name).")
        }
        await reload()
    }

    // MARK: - Account

    func changePassword(_ password: String) async -> String? {
        do {
            try await backend.updatePassword(password)
            showToast("Password changed")
            return nil
        } catch {
            return FriendlyError.message(error, fallback: "Could not change your password. Try again.")
        }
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
        model.auth = .signedIn(DemoBackend.demoUser)
        model.apply(DemoBackend.seed())
        model.tab = tab
        return model
    }
}
