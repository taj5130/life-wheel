package com.lifewheel.app.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.lifewheel.app.backup.ExportFormat
import com.lifewheel.app.backup.ImportException
import com.lifewheel.app.backup.LibraryData
import com.lifewheel.app.backup.nowTimestamp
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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.coroutines.CoroutineContext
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
    /** Check-in stepper position: index into the top-level areas; `tops.size` is the Review step. */
    val step: Int = 0,
)

data class UiMessage(val text: String, val undo: (() -> Unit)? = null)

/** State of the Data screen's import: a validated file waiting for confirmation, or why a file was rejected. */
sealed interface ImportState {
    data object Idle : ImportState
    data class Confirm(val data: LibraryData) : ImportState {
        val areaCount get() = data.areas.size
        val checkInCount get() = data.checkIns.size
    }
    data class Rejected(val message: String) : ImportState
}

/** Shown on the Data screen. */
const val STORAGE_NOTE = "Stored on this phone and included in Android backups."
const val DEMO_STORAGE_NOTE = "Demo data, kept in memory only. Changes are lost when the app closes."

const val DRAFT_ID = "draft"

class AppViewModel(
    private val repo: LifeWheelRepository,
    private val today: () -> LocalDate = { LocalDate.now() },
    initial: Snapshot? = null,
    /** Where data lives, one sentence for the Data screen. */
    val storageNote: String = STORAGE_NOTE,
    private val now: () -> String = ::nowTimestamp,
    /** Where file reading/writing and JSON work run. */
    private val io: CoroutineContext = Dispatchers.IO,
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

    /** Last successful export (ISO timestamp), for the Data screen. */
    private val _lastExportAt = MutableStateFlow<String?>(null)
    val lastExportAt: StateFlow<String?> = _lastExportAt.asStateFlow()

    private val _importState = MutableStateFlow<ImportState>(ImportState.Idle)
    val importState: StateFlow<ImportState> = _importState.asStateFlow()

    /** True while an export, import or erase is running. */
    private val _dataBusy = MutableStateFlow(false)
    val dataBusy: StateFlow<Boolean> = _dataBusy.asStateFlow()

    init {
        if (initial == null) refresh()
        viewModelScope.launch {
            try {
                _lastExportAt.value = repo.lastExportAt()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Not essential; the Data screen then shows no date.
            }
        }
    }

    private fun say(text: String, undo: (() -> Unit)? = null) {
        _messages.tryEmit(UiMessage(text, undo))
    }

    private fun errorText(e: Throwable) =
        e.message?.takeIf { it.isNotBlank() && it.length < 160 } ?: "Something went wrong. Try again."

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

    /** Index of the Review step (one step per top-level area before it). */
    fun reviewStep(d: DataState = _data.value): Int = d.tree.tops.size

    /** Moves the stepper; not an edit, so it doesn't mark the draft unsaved. */
    fun goToStep(i: Int) {
        val last = reviewStep()
        _draft.update { it.copy(step = i.coerceIn(0, last)) }
    }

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

    fun deleteCheckIn(id: String) = launchSafe {
        val old = repo.deleteCheckIn(id) ?: return@launchSafe
        reload()
        say("Check-in deleted") {
            launchSafe {
                // Puts back the same record: same id, createdAt and items.
                repo.restoreCheckIn(old)
                reload()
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
            val changed = repo.archiveArea(id)
            reload()
            say("Removed ${a.name}") {
                launchSafe {
                    repo.unarchiveAreas(changed)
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

    // ---------------------------------------------------------------- data (export, import, erase)

    /** Suggested file name for an export today (local date). */
    fun exportFileName(): String = ExportFormat.fileName(today())

    /** Builds the export file and hands it to [write] (the document the person picked), off the main thread. */
    fun export(write: suspend (String) -> Unit) {
        if (_dataBusy.value) return
        _dataBusy.value = true
        viewModelScope.launch {
            try {
                val t = now()
                withContext(io) { write(ExportFormat.encode(repo.exportData(), exportedAt = t)) }
                repo.setLastExportAt(t)
                _lastExportAt.value = t
                say("Data exported")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                say("Couldn't write the file. Nothing was exported.")
            } finally {
                _dataBusy.value = false
            }
        }
    }

    /** Reads and validates a file; on success asks for confirmation ([ImportState.Confirm]). Changes nothing yet. */
    fun prepareImport(read: suspend () -> String) {
        if (_dataBusy.value) return
        _dataBusy.value = true
        viewModelScope.launch {
            try {
                val data = withContext(io) { ExportFormat.decode(read(), now) }
                _importState.value = ImportState.Confirm(data)
            } catch (e: CancellationException) {
                throw e
            } catch (e: ImportException) {
                _importState.value = ImportState.Rejected(e.message ?: ExportFormat.NOT_AN_EXPORT)
            } catch (e: Exception) {
                _importState.value = ImportState.Rejected("Couldn't read that file.")
            } finally {
                _dataBusy.value = false
            }
        }
    }

    fun cancelImport() {
        _importState.value = ImportState.Idle
    }

    /** Replaces everything on the device with the confirmed file, in one transaction. */
    fun confirmImport() {
        val pending = _importState.value as? ImportState.Confirm ?: return
        _importState.value = ImportState.Idle
        _dataBusy.value = true
        launchSafe {
            try {
                repo.replaceAll(pending.data)
                resetViewState()
                reload()
                say("Imported ${plural(pending.areaCount, "area")} and ${plural(pending.checkInCount, "check-in")}")
            } finally {
                _dataBusy.value = false
            }
        }
    }

    /** Deletes everything (the screen asks the person to type ERASE first). */
    fun eraseAll() {
        _dataBusy.value = true
        launchSafe {
            try {
                repo.eraseAll()
                _lastExportAt.value = null
                resetViewState()
                reload()
                say("All data erased")
            } finally {
                _dataBusy.value = false
            }
        }
    }

    private fun resetViewState() {
        _viewingId.value = null
        _root.value = null
        _draft.value = Draft(date = today())
    }

    private fun plural(n: Int, word: String) = if (n == 1) "1 $word" else "$n ${word}s"
}

object Routes {
    const val WHEEL = "wheel"
    const val CHECKIN = "checkin"
    const val HISTORY = "history"
    const val HISTORY_DETAIL = "history/{id}"
    const val AREAS = "areas"
    const val DATA = "data"
    fun historyDetail(id: String) = "history/$id"
}
