package com.lifewheel.app.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.lifewheel.app.data.AuthGateway
import com.lifewheel.app.data.AuthState
import com.lifewheel.app.data.FriendlyException
import com.lifewheel.app.data.LifeWheelRepository
import com.lifewheel.app.data.SaveItem
import com.lifewheel.app.data.Snapshot
import com.lifewheel.app.data.StarterAreas
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Item
import com.lifewheel.app.scoring.Scoring
import com.lifewheel.app.scoring.Tree
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.math.roundToInt

/** Loaded data. [checkIns] are sorted by date, then createdAt. */
data class DataState(
    val loading: Boolean = true,
    val loaded: Boolean = false,
    val error: String? = null,
    val areas: List<Area> = emptyList(),
    val checkIns: List<CheckIn> = emptyList(),
) {
    val tree: Tree by lazy { Tree(areas) }
    val latest: CheckIn? get() = checkIns.lastOrNull()
    fun checkIn(id: String?): CheckIn? = id?.let { i -> checkIns.firstOrNull { it.id == i } }
}

/**
 * The check-in being written. Only values the user touched are stored; everything else comes from
 * the base check-in (the one being edited, else the latest), so the draft survives area edits.
 */
data class Draft(
    val editingId: String? = null,
    val date: LocalDate,
    val scores: Map<String, Int> = emptyMap(),
    val importance: Map<String, Int> = emptyMap(),
    val notes: Map<String, String> = emptyMap(),
    val reflection: String? = null,
    val dirty: Boolean = false,
    val collapsed: Set<String> = emptySet(),
)

data class UiMessage(val text: String, val undo: (() -> Unit)? = null)

const val DRAFT_ID = "draft"

class AppViewModel(
    private val repo: LifeWheelRepository,
    val auth: AuthGateway,
    private val today: () -> LocalDate = { LocalDate.now() },
    initial: Snapshot? = null,
) : ViewModel() {

    private val _data = MutableStateFlow(
        if (initial != null) DataState(loading = false, loaded = true, areas = initial.areas, checkIns = Scoring.sortCheckIns(initial.checkIns))
        else DataState(),
    )
    val data: StateFlow<DataState> = _data.asStateFlow()

    /** Check-in shown on the Wheel tab; null = latest. */
    private val _viewingId = MutableStateFlow<String?>(null)
    val viewingId: StateFlow<String?> = _viewingId.asStateFlow()

    /** Current level of the wheel and trends (scope area id); null = top level. */
    private val _root = MutableStateFlow<String?>(null)
    val root: StateFlow<String?> = _root.asStateFlow()

    private val _draft = MutableStateFlow(Draft(date = today()))
    val draft: StateFlow<Draft> = _draft.asStateFlow()

    private val _saving = MutableStateFlow(false)
    val saving: StateFlow<Boolean> = _saving.asStateFlow()

    /** Area whose name field should take focus on the Areas tab (just added). */
    private val _focusAreaId = MutableStateFlow<String?>(null)
    val focusAreaId: StateFlow<String?> = _focusAreaId.asStateFlow()

    private val _messages = MutableSharedFlow<UiMessage>(extraBufferCapacity = 8)
    val messages: SharedFlow<UiMessage> = _messages.asSharedFlow()

    /** Route requests ("wheel", "checkin", ...) for the navigation host. */
    private val _nav = MutableSharedFlow<String>(extraBufferCapacity = 4)
    val nav: SharedFlow<String> = _nav.asSharedFlow()

    fun today(): LocalDate = today.invoke()

    init {
        if (initial == null) {
            viewModelScope.launch {
                auth.state.collect { s ->
                    when (s) {
                        is AuthState.SignedIn -> refresh()
                        AuthState.SignedOut -> {
                            _data.value = DataState(loading = false)
                            _viewingId.value = null
                            _root.value = null
                            _draft.value = Draft(date = today())
                        }
                        AuthState.Loading -> Unit
                    }
                }
            }
        }
    }

    private fun say(text: String, undo: (() -> Unit)? = null) {
        _messages.tryEmit(UiMessage(text, undo))
    }

    private fun errorText(e: Throwable) = when (e) {
        is FriendlyException -> e.message ?: "Something went wrong."
        is java.io.IOException -> "Can't reach the server. Check your connection and try again."
        else -> e.message?.takeIf { it.length < 160 } ?: "Something went wrong. Try again."
    }

    private fun launchSafe(block: suspend () -> Unit) = viewModelScope.launch {
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            say(errorText(e))
            reload()
        }
    }

    fun refresh() {
        viewModelScope.launch {
            _data.update { it.copy(loading = true, error = null) }
            try {
                reload()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _data.update { it.copy(loading = false, error = errorText(e)) }
            }
        }
    }

    private suspend fun reload() {
        val snap = repo.load()
        _data.value = DataState(loading = false, loaded = true, areas = snap.areas, checkIns = Scoring.sortCheckIns(snap.checkIns))
        fixRoot()
        if (_data.value.checkIn(_viewingId.value) == null) _viewingId.value = null
    }

    // ---------------------------------------------------------------- wheel

    fun viewedCheckIn(d: DataState = _data.value): CheckIn? = d.checkIn(_viewingId.value) ?: d.latest

    fun setRoot(id: String?) {
        _root.value = id
        fixRoot()
    }

    private fun fixRoot() {
        val t = _data.value.tree
        var r = _root.value
        var guard = 0
        while (r != null && guard++ < 50) {
            val a = t.byId[r]
            if (a != null && t.hasKids(r)) break
            r = a?.parentId
        }
        _root.value = r
    }

    fun showOnWheel(id: String?) {
        _viewingId.value = if (id == _data.value.latest?.id) null else id
        _nav.tryEmit(Routes.WHEEL)
    }

    fun backToLatest() {
        _viewingId.value = null
    }

    fun startWithSuggested() = launchSafe {
        val maxOrder = _data.value.areas.filter { it.parentId == null }.maxOfOrNull { it.sortOrder } ?: -1
        StarterAreas.create(repo, maxOrder + 1)
        reload()
    }

    fun showCheckInTab() {
        _nav.tryEmit(Routes.CHECKIN)
    }

    fun startFromScratch() {
        _nav.tryEmit(Routes.AREAS)
    }

    // ---------------------------------------------------------------- check-in draft

    /** The check-in the draft starts from (edited one, else latest). */
    fun draftBase(d: DataState = _data.value, draft: Draft = _draft.value): CheckIn? =
        if (draft.editingId != null) d.checkIn(draft.editingId) else d.latest

    fun baseScore(t: Tree, base: CheckIn?, a: Area): Int =
        Scoring.inherited(t, base, a)?.roundToInt()?.coerceIn(0, 10) ?: 5

    fun baseImportance(base: CheckIn?, a: Area): Int = Scoring.importance(base, a)

    /** The draft as a CheckIn, for live scoring. */
    fun draftCheckIn(d: DataState = _data.value, draft: Draft = _draft.value): CheckIn {
        val t = d.tree
        val base = draftBase(d, draft)
        val items = t.areas.associate { a ->
            val leaf = !t.hasKids(a.id)
            a.id to Item(
                score = if (leaf) (draft.scores[a.id] ?: baseScore(t, base, a)).toDouble() else null,
                importance = draft.importance[a.id] ?: baseImportance(base, a),
                note = if (t.parentOf(a) == null) draft.notes[a.id] ?: editedNote(draft, base, a) else null,
            )
        }
        return CheckIn(
            id = draft.editingId ?: DRAFT_ID,
            date = draft.date.toString(),
            createdAt = base?.createdAt?.takeIf { draft.editingId != null } ?: "9999",
            reflection = draft.reflection ?: base?.reflection?.takeIf { draft.editingId != null } ?: "",
            items = items,
        )
    }

    private fun editedNote(draft: Draft, base: CheckIn?, a: Area): String? =
        if (draft.editingId != null) base?.items?.get(a.id)?.note else null

    /** What the draft compares with: the check-in before the edited one, else the latest. */
    fun draftPrevious(d: DataState = _data.value, draft: Draft = _draft.value): CheckIn? =
        if (draft.editingId != null) Scoring.previousOf(d.checkIns, d.checkIn(draft.editingId)) else d.latest

    private fun edit(f: (Draft) -> Draft) = _draft.update { f(it).copy(dirty = true) }

    fun setScore(id: String, v: Int) = edit { it.copy(scores = it.scores + (id to v.coerceIn(0, 10))) }
    fun setImportance(id: String, v: Int) = edit { it.copy(importance = it.importance + (id to v.coerceIn(0, 5))) }
    fun setNote(id: String, v: String) = edit { it.copy(notes = it.notes + (id to v.take(1000))) }
    fun setReflection(v: String) = edit { it.copy(reflection = v.take(5000)) }
    fun setDate(v: LocalDate) = edit { it.copy(date = v) }
    fun toggleCollapsed(id: String) = _draft.update { it.copy(collapsed = if (id in it.collapsed) it.collapsed - id else it.collapsed + id) }

    fun discardDraft() {
        _draft.value = Draft(date = today())
    }

    fun editCheckIn(id: String) {
        val c = _data.value.checkIn(id) ?: return
        _draft.value = Draft(editingId = id, date = LocalDate.parse(c.date))
        _nav.tryEmit(Routes.CHECKIN)
    }

    fun saveDraft() {
        if (_saving.value) return
        val d = _data.value
        val draft = _draft.value
        val c = draftCheckIn(d, draft)
        val t = d.tree
        val items = t.areas.map { a ->
            val it = c.items.getValue(a.id)
            SaveItem(
                areaId = a.id,
                score = if (!t.hasKids(a.id)) it.score?.roundToInt() else null,
                importance = it.importance,
                note = if (t.parentOf(a) == null) it.note?.trim()?.ifEmpty { null } else null,
            )
        }
        viewModelScope.launch {
            _saving.value = true
            try {
                val id = repo.saveCheckIn(draft.editingId, draft.date.toString(), c.reflection.trim(), items)
                reload()
                _draft.value = Draft(date = today())
                _viewingId.value = if (id == _data.value.latest?.id) null else id
                _nav.tryEmit(Routes.WHEEL)
                say("Check-in saved")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                say(errorText(e))
            } finally {
                _saving.value = false
            }
        }
    }

    fun deleteCheckIn(id: String) {
        val old = _data.value.checkIn(id) ?: return
        launchSafe {
            repo.deleteCheckIn(id)
            reload()
            say("Check-in deleted") {
                launchSafe {
                    // Re-save the deleted check-in with its old values.
                    val known = _data.value.areas.map { it.id }.toSet()
                    val items = old.items.filterKeys { it in known }
                        .map { (areaId, v) -> SaveItem(areaId, v.score?.roundToInt(), v.importance, v.note) }
                    repo.saveCheckIn(null, old.date, old.reflection, items)
                    reload()
                }
            }
        }
    }

    // ---------------------------------------------------------------- areas

    fun addArea(parentId: String?) = launchSafe {
        val siblings = _data.value.areas.filter { it.parentId == parentId }
        val order = (siblings.maxOfOrNull { it.sortOrder } ?: -1) + 1
        val a = repo.addArea(if (parentId == null) "New area" else "New sub-area", parentId, order)
        _focusAreaId.value = a.id
        reload()
    }

    fun focusHandled() {
        _focusAreaId.value = null
    }

    fun renameArea(id: String, name: String) {
        val clean = name.trim().take(60)
        val current = _data.value.areas.firstOrNull { it.id == id } ?: return
        if (clean.isEmpty() || clean == current.name) return
        _data.update { d -> d.copy(areas = d.areas.map { if (it.id == id) it.copy(name = clean) else it }) }
        launchSafe { repo.renameArea(id, clean) }
    }

    fun moveArea(id: String, up: Boolean) {
        val t = _data.value.tree
        val a = t.byId[id] ?: return
        val sibs = if (t.parentOf(a) == null) t.tops else t.kidsOf(a.parentId!!)
        val i = sibs.indexOfFirst { it.id == id }
        val j = if (up) i - 1 else i + 1
        if (i < 0 || j !in sibs.indices) return
        val b = sibs[j]
        val orders: Map<String, Int> = if (a.sortOrder != b.sortOrder) {
            mapOf(a.id to b.sortOrder, b.id to a.sortOrder)
        } else {
            // Equal sort orders: renumber the siblings, then swap.
            val ids = sibs.map { it.id }.toMutableList()
            ids[i] = b.id
            ids[j] = a.id
            ids.withIndex().associate { it.value to it.index }
        }
        _data.update { d -> d.copy(areas = d.areas.map { x -> orders[x.id]?.let { x.copy(sortOrder = it) } ?: x }) }
        launchSafe { repo.setSortOrders(orders) }
    }

    fun removeArea(id: String) {
        val a = _data.value.tree.byId[id] ?: return
        launchSafe {
            repo.setAreaArchived(id, true)
            reload()
            say("Removed ${a.name}") {
                launchSafe {
                    repo.setAreaArchived(id, false)
                    reload()
                }
            }
        }
    }

    /** Number of sub-areas (all levels) under [id]. */
    fun descendantCount(id: String): Int {
        val t = _data.value.tree
        fun count(x: String): Int = t.kidsOf(x).sumOf { 1 + count(it.id) }
        return count(id)
    }

    // ---------------------------------------------------------------- account

    fun signOut() = launchSafe { auth.signOut() }

    fun deleteAccount(onDone: () -> Unit = {}) = launchSafe {
        auth.deleteAccount()
        onDone()
    }

    fun changePassword(password: String) = launchSafe {
        auth.updatePassword(password)
        say("Password changed")
    }
}

object Routes {
    const val WHEEL = "wheel"
    const val CHECKIN = "checkin"
    const val HISTORY = "history"
    const val HISTORY_DETAIL = "history/{id}"
    const val AREAS = "areas"
    const val ACCOUNT = "account"
    fun historyDetail(id: String) = "history/$id"
}
