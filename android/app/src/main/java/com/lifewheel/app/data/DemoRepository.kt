package com.lifewheel.app.data

import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Item
import com.lifewheel.app.backup.AreaRecord
import com.lifewheel.app.backup.CheckInRecord
import com.lifewheel.app.backup.ItemRecord
import com.lifewheel.app.backup.LibraryData
import com.lifewheel.app.backup.nowTimestamp
import java.util.UUID

/** In-memory data for the DEMO build flag and tests. Same behaviour as [RoomRepository]; nothing is stored. */
class DemoRepository(seed: LibraryData = DemoData.library(), private val now: () -> String = ::nowTimestamp) : LifeWheelRepository {
    constructor(seed: Snapshot) : this(DemoData.records(seed))

    private val lock = Any()
    private val areas = seed.areas.toMutableList()
    private val checkIns = seed.checkIns.toMutableList()
    private var lastExport: String? = null

    override suspend fun exportData(): LibraryData = synchronized(lock) { LibraryData(areas.toList(), checkIns.toList()) }

    override suspend fun saveCheckIn(id: String?, date: String, reflection: String, items: List<SaveItem>): String =
        synchronized(lock) {
            val t = now()
            val rows = items.map { ItemRecord(it.areaId, it.score, it.importance, it.note) }
            if (id == null) {
                val c = CheckInRecord(UUID.randomUUID().toString(), date, reflection, t, t, rows)
                checkIns += c
                c.id
            } else {
                val i = checkIns.indexOfFirst { it.id == id }
                require(i >= 0) { "That check-in no longer exists." }
                checkIns[i] = checkIns[i].copy(date = date, reflection = reflection, updatedAt = t, items = rows)
                id
            }
        }

    override suspend fun deleteCheckIn(id: String): CheckInRecord? = synchronized(lock) {
        val i = checkIns.indexOfFirst { it.id == id }
        if (i < 0) null else checkIns.removeAt(i)
    }

    override suspend fun restoreCheckIn(record: CheckInRecord) {
        synchronized(lock) {
            checkIns.removeAll { it.id == record.id }
            checkIns += record
        }
    }

    override suspend fun addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int): Area =
        synchronized(lock) {
            val t = now()
            val a = AreaRecord(UUID.randomUUID().toString(), parentId, name.trim(), sortOrder, defaultImportance, null, t, t)
            areas += a
            a.toArea()
        }

    override suspend fun renameArea(id: String, name: String) {
        synchronized(lock) { areas.replaceAll { if (it.id == id) it.copy(name = name.trim(), updatedAt = now()) else it } }
    }

    override suspend fun setSortOrders(orders: Map<String, Int>) {
        synchronized(lock) { areas.replaceAll { a -> orders[a.id]?.let { a.copy(sortOrder = it, updatedAt = now()) } ?: a } }
    }

    override suspend fun archiveArea(id: String): List<String> = synchronized(lock) {
        val branch = mutableSetOf(id)
        var grew = true
        while (grew) {
            grew = false
            for (a in areas) if (a.parentId in branch && branch.add(a.id)) grew = true
        }
        val t = now()
        val changed = areas.filter { it.id in branch && it.archivedAt == null }.map { it.id }
        areas.replaceAll { if (it.id in changed) it.copy(archivedAt = t, updatedAt = t) else it }
        changed
    }

    override suspend fun unarchiveAreas(ids: List<String>) {
        synchronized(lock) {
            val t = now()
            areas.replaceAll { if (it.id in ids) it.copy(archivedAt = null, updatedAt = t) else it }
        }
    }

    override suspend fun replaceAll(data: LibraryData) {
        synchronized(lock) {
            areas.clear(); areas += data.areas
            checkIns.clear(); checkIns += data.checkIns
        }
    }

    override suspend fun eraseAll() {
        synchronized(lock) {
            areas.clear()
            checkIns.clear()
            lastExport = null
        }
    }

    override suspend fun lastExportAt(): String? = synchronized(lock) { lastExport }

    override suspend fun setLastExportAt(timestamp: String) {
        synchronized(lock) { lastExport = timestamp }
    }
}

/** Starter areas with Sleep split into two sub-areas, and four check-ins with shifting importance. */
object DemoData {
    fun areas(): List<Area> = listOf(
        Area("health", null, "Health & body", 0, 5),
        Area("sleep", "health", "Sleep", 0, 5),
        Area("bed", "sleep", "Consistent bedtime", 0, 3),
        Area("quality", "sleep", "Sleep quality", 1, 4),
        Area("move", "health", "Movement", 1, 4),
        Area("food", "health", "Food", 2, 3),
        Area("work", null, "Work & career", 1, 4),
        Area("money", null, "Money", 2, 3),
        Area("love", null, "Partner & love", 3, 4),
        Area("fam", null, "Family & friends", 4, 4),
        Area("fun", null, "Fun & play", 5, 2),
        Area("learn", null, "Growth & learning", 6, 3),
        Area("home", null, "Home & surroundings", 7, 2),
    )

    private val order = listOf("health", "work", "money", "love", "fam", "fun", "learn", "home")
    private val leafOrder = listOf("bed", "quality", "move", "food", "work", "money", "love", "fam", "fun", "learn", "home")

    private fun checkIn(
        id: String,
        date: String,
        top: List<Int>,
        sub: List<Int>, // importance of sleep, bed, quality, move, food
        scores: List<Int>, // in leafOrder
        reflection: String,
        notes: Map<String, String> = emptyMap(),
    ): CheckIn {
        val items = mutableMapOf<String, Item>()
        order.forEachIndexed { i, id2 -> items[id2] = Item(null, top[i], notes[id2]) }
        listOf("sleep", "bed", "quality", "move", "food").forEachIndexed { i, id2 -> items[id2] = Item(null, sub[i]) }
        leafOrder.forEachIndexed { i, id2 ->
            val old = items[id2]!!
            items[id2] = old.copy(score = scores[i].toDouble())
        }
        return CheckIn(id, date, date + "T19:30:00Z", reflection, items)
    }

    fun checkIns(): List<CheckIn> = listOf(
        checkIn(
            "demo-1", "2026-09-16",
            top = listOf(4, 5, 3, 3, 4, 2, 3, 2), sub = listOf(5, 3, 4, 4, 3),
            scores = listOf(3, 5, 5, 6, 6, 4, 6, 7, 3, 5, 6),
            reflection = "Busy quarter. Work is eating the evenings and I'm going to bed late most nights.",
            notes = mapOf("work" to "Launch crunch until October."),
        ),
        checkIn(
            "demo-2", "2026-10-14",
            top = listOf(5, 4, 3, 4, 4, 2, 3, 2), sub = listOf(5, 3, 4, 4, 3),
            scores = listOf(4, 5, 6, 6, 6, 5, 5, 7, 4, 6, 6),
            reflection = "Started walking at lunch. Launch is done.",
            notes = mapOf("health" to "Walking 3x a week."),
        ),
        checkIn(
            "demo-3", "2026-11-11",
            top = listOf(5, 4, 3, 4, 4, 2, 3, 2), sub = listOf(5, 4, 4, 4, 3),
            scores = listOf(4, 6, 7, 6, 7, 5, 5, 6, 6, 7, 7),
            reflection = "Good month overall. Weekends with friends again.",
        ),
        checkIn(
            "demo-4", "2026-12-03",
            top = listOf(5, 3, 3, 5, 4, 1, 3, 2), sub = listOf(5, 4, 4, 4, 3),
            scores = listOf(3, 6, 7, 6, 7, 5, 4, 6, 9, 7, 7),
            reflection = "We barely talk at dinner. Phones away after 9, and a proper date night before the next check-in.",
            notes = mapOf("love" to "Both tired, short with each other.", "health" to "Bedtime slipping past midnight."),
        ),
    )

    fun snapshot() = Snapshot(areas(), checkIns())

    fun library(): LibraryData = records(snapshot())

    /** Scoring shapes to stored records (items in area order; timestamps made up from the dates). */
    fun records(s: Snapshot): LibraryData {
        val t = "2026-09-01T09:00:00Z"
        val order = s.areas.withIndex().associate { it.value.id to it.index }
        return LibraryData(
            areas = s.areas.map {
                AreaRecord(it.id, it.parentId, it.name, it.sortOrder, it.defaultImportance, if (it.archived) t else null, t, t)
            },
            checkIns = s.checkIns.map { c ->
                CheckInRecord(
                    c.id, c.date, c.reflection, c.createdAt, c.createdAt,
                    c.items.entries.sortedBy { order[it.key] ?: Int.MAX_VALUE }
                        .map { (id, v) -> ItemRecord(id, v.score?.toInt(), v.importance, v.note) },
                )
            },
        )
    }
}
