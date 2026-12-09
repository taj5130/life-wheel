package com.lifewheel.app.ui

import android.os.Looper
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.lifewheel.app.data.DemoAuth
import com.lifewheel.app.data.DemoData
import com.lifewheel.app.data.DemoRepository
import com.lifewheel.app.data.Snapshot
import com.lifewheel.app.scoring.Scoring
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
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
        return AppViewModel(repo, DemoAuth(), today = { today }, initial = snap) to repo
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

    @Test
    fun deleteCheckInRemovesIt() {
        val (vm, _) = vm()
        vm.deleteCheckIn("demo-4")
        idle()
        assertEquals(3, vm.data.value.checkIns.size)
        assertEquals("demo-3", vm.data.value.latest!!.id)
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
        val vm = AppViewModel(repo, DemoAuth(), today = { today }, initial = Snapshot(emptyList(), emptyList()))
        vm.startWithSuggested()
        idle()
        val t = vm.data.value.tree
        assertEquals(8, t.tops.size)
        assertEquals(listOf("Sleep", "Movement", "Food"), t.kidsOf(t.tops[0].id).map { it.name })
        assertEquals(5, t.tops[0].defaultImportance)
    }
}
