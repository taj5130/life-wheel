package com.lifewheel.app.data

import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.lifewheel.app.backup.ExportFormat
import com.lifewheel.app.backup.LibraryData
import com.lifewheel.app.backup.SpecFiles
import com.lifewheel.app.data.room.LifeWheelDatabase
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

/** The Room repository on Robolectric's SQLite, with an in-memory database. */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [35])
class RoomRepositoryTest {
    private lateinit var db: LifeWheelDatabase
    private lateinit var repo: RoomRepository
    private var clock = 0

    @Before
    fun setUp() {
        db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), LifeWheelDatabase::class.java)
            .allowMainThreadQueries()
            .build()
        repo = RoomRepository(db, now = { "2026-12-09T10:00:%02dZ".format(clock++) })
    }

    @After
    fun tearDown() = db.close()

    private fun example(): LibraryData = ExportFormat.decode(SpecFiles.exportExample())

    @Test
    fun importThenExportIsTheExample() = runBlocking {
        repo.replaceAll(example())
        val snap = repo.load()
        assertEquals(14, snap.areas.size)
        assertEquals(4, snap.checkIns.size)
        val text = ExportFormat.encode(repo.exportData(), exportedAt = "2026-12-09T18:30:00Z")
        assertEquals(SpecFiles.exportExample(), text)
    }

    @Test
    fun importReplacesEverything() = runBlocking {
        repo.addArea("Old area", null, 0)
        repo.saveCheckIn(null, "2026-01-01", "old", emptyList())
        repo.replaceAll(example())
        val names = repo.load().areas.map { it.name }
        assertTrue("Old area" !in names)
        assertEquals(4, repo.load().checkIns.size)
    }

    @Test
    fun saveEditKeepsIdAndCreatedAt() = runBlocking {
        val a = repo.addArea("Health", null, 0, 5)
        val id = repo.saveCheckIn(null, "2026-12-01", "first", listOf(SaveItem(a.id, 6, 5, "note")))
        val before = repo.exportData().checkIns.single()
        repo.saveCheckIn(id, "2026-12-02", "edited", listOf(SaveItem(a.id, 8, 4, null)))
        val after = repo.exportData().checkIns.single()
        assertEquals(id, after.id)
        assertEquals(before.createdAt, after.createdAt)
        assertNotEquals(before.updatedAt, after.updatedAt)
        assertEquals("2026-12-02", after.date)
        assertEquals("edited", after.reflection)
        assertEquals(8, after.items.single().score)
        assertNull(after.items.single().note)
    }

    @Test
    fun deleteThenRestoreGivesBackTheSameRecord() = runBlocking {
        repo.replaceAll(example())
        val before = repo.exportData()
        val target = before.checkIns[2]
        val deleted = repo.deleteCheckIn(target.id)!!
        assertEquals(target, deleted)
        assertEquals(3, repo.exportData().checkIns.size)
        repo.restoreCheckIn(deleted)
        assertEquals(
            ExportFormat.encode(before, "2026-12-09T18:30:00Z"),
            ExportFormat.encode(repo.exportData(), "2026-12-09T18:30:00Z"),
        )
        assertNull(repo.deleteCheckIn("missing"))
    }

    @Test
    fun archiveBranchAndUndoTouchOnlyThatSet() = runBlocking {
        val top = repo.addArea("Health", null, 0)
        val kid = repo.addArea("Sleep", top.id, 0)
        val grandkid = repo.addArea("Bedtime", kid.id, 0)
        val other = repo.addArea("Food", top.id, 1)
        // Food was removed on its own earlier.
        assertEquals(listOf(other.id), repo.archiveArea(other.id))
        val changed = repo.archiveArea(top.id)
        assertEquals(setOf(top.id, kid.id, grandkid.id), changed.toSet())
        assertTrue(repo.load().areas.all { it.archived })
        repo.unarchiveAreas(changed)
        val archived = repo.load().areas.filter { it.archived }.map { it.id }
        assertEquals(listOf(other.id), archived)
    }

    @Test
    fun renameReorderAndLastExport() = runBlocking {
        val a = repo.addArea("A", null, 0)
        val b = repo.addArea("B", null, 1)
        repo.renameArea(a.id, "  Alpha ")
        repo.setSortOrders(mapOf(a.id to 1, b.id to 0))
        val areas = repo.load().areas.associateBy { it.id }
        assertEquals("Alpha", areas[a.id]!!.name)
        assertEquals(1, areas[a.id]!!.sortOrder)
        assertEquals(0, areas[b.id]!!.sortOrder)

        assertNull(repo.lastExportAt())
        repo.setLastExportAt("2026-12-09T18:30:00Z")
        assertEquals("2026-12-09T18:30:00Z", repo.lastExportAt())
    }

    @Test
    fun eraseAllLeavesNothing() = runBlocking {
        repo.replaceAll(example())
        repo.setLastExportAt("2026-12-09T18:30:00Z")
        repo.eraseAll()
        val d = repo.exportData()
        assertTrue(d.areas.isEmpty() && d.checkIns.isEmpty())
        assertNull(repo.lastExportAt())
    }
}
