package com.lifewheel.app.ui

import android.os.Looper
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.lifewheel.app.backup.ExportFormat
import com.lifewheel.app.backup.SpecFiles
import com.lifewheel.app.data.DemoData
import com.lifewheel.app.data.DemoRepository
import com.lifewheel.app.data.Snapshot
import com.lifewheel.app.scoring.Scoring
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.time.LocalDate

/** Check-in, history and area flows against the in-memory demo repository. */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [35])
class AppViewModelTest {
    private val today = LocalDate.of(2026, 12, 9)
    private fun idle() = shadowOf(Looper.getMainLooper()).idle()

    private fun vm(): Pair<AppViewModel, DemoRepository> {
        val snap = DemoData.snapshot()
        val repo = DemoRepository(snap)
        return AppViewModel(repo, today = { today }, initial = snap, now = { "2026-12-09T12:00:00Z" }, io = Dispatchers.Unconfined) to repo
    }

    @Test
    fun newDraftStartsFromLatestAndSavesOneItemPerActiveArea() {
        val (vm, repo) = vm()
        val d = vm.data.value
        val draft = vm.draftCheckIn()
        val latest = d.latest!!
        assertEquals(Scoring.overall(d.tree, latest)!!, Scoring.overall(d.tree, draft)!!, 1e-9)
        assertEquals(latest.id, vm.draftPrevious()?.id)

        vm.setScore("bed", 8)
        vm.setImportance("fun", 0)
        vm.setNote("love", "Date night booked")
        vm.setReflection("Better week.")
        vm.saveDraft()
        idle()

        val after = vm.data.value
        assertEquals(5, after.checkIns.size)
        val saved = after.latest!!
        assertEquals("2026-12-09", saved.date)
        assertEquals("Better week.", saved.reflection)
        assertEquals(after.tree.areas.size, saved.items.size)
        assertEquals(8.0, saved.items["bed"]!!.score!!, 0.0)
        assertNull("parents carry no score", saved.items["sleep"]!!.score)
        assertEquals(0, saved.items["fun"]!!.importance)
        assertEquals("Date night booked", saved.items["love"]!!.note)
        assertNull("notes only on top-level areas", saved.items["bed"]!!.note)
        assertTrue("draft reset after save", !vm.draft.value.dirty)
    }

    @Test
    fun editingComparesWithTheCheckInBeforeIt() {
        val (vm, _) = vm()
        vm.editCheckIn("demo-3")
        idle()
        assertEquals("demo-2", vm.draftPrevious()?.id)
        assertEquals("Good month overall. Weekends with friends again.", vm.draftCheckIn().reflection)
        vm.setScore("money", 9)
        vm.saveDraft()
        idle()
        val d = vm.data.value
        assertEquals(4, d.checkIns.size)
        assertEquals(9.0, d.checkIn("demo-3")!!.items["money"]!!.score!!, 0.0)
    }

    @Test
    fun removeAreaArchivesBranchAndUndoRestoresIt() {
        val (vm, _) = vm()
        assertEquals(5, vm.descendantCount("health"))
        vm.removeArea("health")
        idle()
        val t = vm.data.value.tree
        assertNull(t.byId["health"])
        assertNull(t.byId["bed"])
    }

    @Test
    fun moveSwapsSiblingsAndAddAreaAppends() {
        val (vm, _) = vm()
        vm.moveArea("work", up = true)
        idle()
        assertEquals(listOf("work", "health"), vm.data.value.tree.tops.take(2).map { it.id })
        vm.addArea("money")
        idle()
        val kids = vm.data.value.tree.kidsOf("money")
        assertEquals(1, kids.size)
        assertEquals("New sub-area", kids[0].name)
        assertEquals(kids[0].id, vm.focusAreaId.value)
        vm.renameArea(kids[0].id, "  Savings  ")
        idle()
        assertEquals("Savings", vm.data.value.tree.byId[kids[0].id]!!.name)
    }

    /** Collects the view model's messages (toasts) from now on. */
    private fun messages(vm: AppViewModel): MutableList<UiMessage> {
        val out = mutableListOf<UiMessage>()
        CoroutineScope(Dispatchers.Main.immediate).launch { vm.messages.collect { out += it } }
        return out
    }

    @Test
    fun deleteCheckInRemovesItAndUndoRestoresTheSameRecord() {
        val (vm, repo) = vm()
        val msgs = messages(vm)
        val before = runBlocking { repo.exportData() }.checkIns.first { it.id == "demo-4" }
        vm.deleteCheckIn("demo-4")
        idle()
        assertEquals(3, vm.data.value.checkIns.size)
        assertEquals("demo-3", vm.data.value.latest!!.id)

        val toast = msgs.last()
        assertEquals("Check-in deleted", toast.text)
        toast.undo!!.invoke()
        idle()
        assertEquals(4, vm.data.value.checkIns.size)
        assertEquals(before, runBlocking { repo.exportData() }.checkIns.first { it.id == "demo-4" })
        assertEquals("demo-4", vm.data.value.latest!!.id)
    }

    @Test
    fun removeAreaUndoRestoresOnlyThatBranch() {
        val (vm, _) = vm()
        val msgs = messages(vm)
        vm.removeArea("food")
        idle()
        vm.removeArea("health")
        idle()
        msgs.last().undo!!.invoke()
        idle()
        val t = vm.data.value.tree
        assertEquals("Health & body", t.byId["health"]?.name)
        assertEquals("Sleep", t.byId["sleep"]?.name)
        assertNull("Food was removed separately and stays removed", t.byId["food"])
    }

    @Test
    fun importAsksFirstThenReplacesEverything() {
        val (vm, repo) = vm()
        vm.prepareImport { "{\"format\":\"life-wheel\",\"version\":3}" }
        idle()
        assertEquals(ImportState.Rejected(ExportFormat.NEWER_VERSION), vm.importState.value)
        assertEquals("nothing changed", 4, vm.data.value.checkIns.size)
        assertEquals("demo-4", vm.data.value.latest!!.id)
        vm.cancelImport()

        vm.prepareImport { SpecFiles.exportExample() }
        idle()
        val confirm = vm.importState.value as ImportState.Confirm
        assertEquals(14, confirm.areaCount)
        assertEquals(4, confirm.checkInCount)
        assertEquals("demo-4", vm.data.value.latest!!.id)

        vm.confirmImport()
        idle()
        val d = vm.data.value
        assertEquals(ImportState.Idle, vm.importState.value)
        assertEquals(14, d.areas.size)
        assertEquals(4, d.checkIns.size)
        assertEquals("2026-12-03", d.latest!!.date)
        assertEquals(5.85, Scoring.overall(d.tree, d.latest)!!, 0.005)
        assertEquals(14, runBlocking { repo.exportData() }.areas.size)
    }

    @Test
    fun exportWritesTheFileAndRemembersWhen() {
        val (vm, _) = vm()
        var written: String? = null
        assertEquals("life-wheel-2026-12-09.json", vm.exportFileName())
        vm.export { written = it }
        idle()
        assertEquals("2026-12-09T12:00:00Z", vm.lastExportAt.value)
        val back = ExportFormat.decode(written!!)
        assertEquals("2026-12-09T12:00:00Z", back.exportedAt)
        assertEquals(13, back.areas.size)
        assertEquals(4, back.checkIns.size)
    }

    @Test
    fun eraseAllEmptiesTheApp() {
        val (vm, _) = vm()
        vm.setRoot("health")
        vm.eraseAll()
        idle()
        assertTrue(vm.data.value.areas.isEmpty())
        assertTrue(vm.data.value.checkIns.isEmpty())
        assertNull(vm.root.value)
    }

    @Test
    fun drillRootFallsBackWhenAreaHasNoKids() {
        val (vm, _) = vm()
        vm.setRoot("bed")
        assertEquals("sleep", vm.root.value)
        vm.setRoot("health")
        assertEquals("health", vm.root.value)
    }

    @Test
    fun emptyStartWithSuggestedCreatesStarterSet() {
        val repo = DemoRepository(Snapshot(emptyList(), emptyList()))
        val vm = AppViewModel(repo, today = { today }, initial = Snapshot(emptyList(), emptyList()))
        vm.startWithSuggested()
        idle()
        val t = vm.data.value.tree
        assertEquals(8, t.tops.size)
        assertEquals(listOf("Sleep", "Movement", "Food"), t.kidsOf(t.tops[0].id).map { it.name })
        assertEquals(5, t.tops[0].defaultImportance)
    }

    @Test
    fun stepperKeepsItsPlaceAndResetsAfterSaveOrDiscard() {
        val (vm, _) = vm()
        val review = vm.reviewStep()
        assertEquals(8, review)
        assertEquals(0, vm.draft.value.step)

        vm.goToStep(2)
        assertTrue("moving between steps is not an edit", !vm.draft.value.dirty)
        vm.setScore("money", 9)
        vm.goToStep(99)
        assertEquals("clamped to Review", review, vm.draft.value.step)
        vm.goToStep(-1)
        assertEquals(0, vm.draft.value.step)
        vm.goToStep(3)
        assertEquals("edits survive step changes", 9.0, vm.draftCheckIn().items["money"]!!.score!!, 0.0)
        assertEquals(3, vm.draft.value.step)
        assertTrue(vm.draft.value.dirty)

        vm.discardDraft()
        assertEquals(0, vm.draft.value.step)
        assertTrue(!vm.draft.value.dirty)

        vm.goToStep(review)
        vm.setReflection("Fine.")
        vm.saveDraft()
        idle()
        assertEquals("a saved draft starts again at the first area", 0, vm.draft.value.step)

        vm.goToStep(4)
        vm.editCheckIn("demo-2")
        idle()
        assertEquals("editing starts at the first area", 0, vm.draft.value.step)
    }
}
