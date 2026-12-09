package com.lifewheel.app.data

import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.backup.CheckInRecord
import com.lifewheel.app.backup.LibraryData

/** Everything the app loads at once: all areas (archived included) and all check-ins, in scoring shapes. */
data class Snapshot(val areas: List<Area>, val checkIns: List<CheckIn>)

fun LibraryData.toSnapshot() = Snapshot(areas.map { it.toArea() }, checkIns.map { it.toCheckIn() })

/** One item of a check-in being saved. */
data class SaveItem(val areaId: String, val score: Int?, val importance: Int, val note: String?)

/**
 * Data operations from spec section 2, each atomic. Data lives only on the device: Room in the app,
 * in memory for the DEMO build flag and tests.
 */
interface LifeWheelRepository {
    suspend fun load(): Snapshot = exportData().toSnapshot()

    /** Every stored record, for export (and for [load]). */
    suspend fun exportData(): LibraryData

    /** Create (id = null) or replace a check-in's date, reflection and items. Keeps id and createdAt. Returns its id. */
    suspend fun saveCheckIn(id: String?, date: String, reflection: String, items: List<SaveItem>): String

    /** Deletes a check-in and returns the deleted record (for undo), or null if there was none. */
    suspend fun deleteCheckIn(id: String): CheckInRecord?

    /** Undo of [deleteCheckIn]: puts back the same record, same id and createdAt. */
    suspend fun restoreCheckIn(record: CheckInRecord)

    /** Insert an area with default importance 3. */
    suspend fun addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int = 3): Area

    suspend fun renameArea(id: String, name: String)

    /** Update sortOrder of the given areas (used to swap two siblings). */
    suspend fun setSortOrders(orders: Map<String, Int>)

    /** Sets archivedAt on the area and its whole subtree; returns the ids it changed (for undo). */
    suspend fun archiveArea(id: String): List<String>

    /** Undo of [archiveArea]: clears archivedAt on exactly those areas. */
    suspend fun unarchiveAreas(ids: List<String>)

    /** Import: replaces all areas and check-ins in one transaction. */
    suspend fun replaceAll(data: LibraryData)

    /** Deletes everything stored on the device. */
    suspend fun eraseAll()

    /** ISO timestamp of the last successful export, or null. */
    suspend fun lastExportAt(): String?

    suspend fun setLastExportAt(timestamp: String)
}

/** Starter areas ("Start with suggested areas"), spec section 4. */
object StarterAreas {
    data class Node(val name: String, val importance: Int, val kids: List<Node> = emptyList())

    val tree = listOf(
        Node("Health & body", 5, listOf(Node("Sleep", 5), Node("Movement", 4), Node("Food", 3))),
        Node("Work & career", 4),
        Node("Money", 3),
        Node("Partner & love", 4),
        Node("Family & friends", 4),
        Node("Fun & play", 2),
        Node("Growth & learning", 3),
        Node("Home & surroundings", 2),
    )

    suspend fun create(repo: LifeWheelRepository, startOrder: Int = 0) {
        suspend fun add(nodes: List<Node>, parentId: String?, base: Int) {
            nodes.forEachIndexed { i, n ->
                val a = repo.addArea(n.name, parentId, base + i, n.importance)
                add(n.kids, a.id, 0)
            }
        }
        add(tree, null, startOrder)
    }
}
