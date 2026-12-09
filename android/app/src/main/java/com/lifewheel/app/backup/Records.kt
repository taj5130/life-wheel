package com.lifewheel.app.backup

import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Item
import java.text.Collator
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Locale

// Stored records (spec section 2), the same fields as the export file. Pure Kotlin, no Android imports.

data class AreaRecord(
    val id: String,
    val parentId: String?,
    val name: String,
    val sortOrder: Int,
    val defaultImportance: Int,
    /** ISO timestamp; null = active. */
    val archivedAt: String?,
    val createdAt: String,
    val updatedAt: String,
) {
    fun toArea() = Area(id, parentId, name, sortOrder, defaultImportance, archived = archivedAt != null)
}

data class ItemRecord(val areaId: String, val score: Int?, val importance: Int, val note: String?)

data class CheckInRecord(
    val id: String,
    /** Calendar date "YYYY-MM-DD", never converted through UTC. */
    val date: String,
    val reflection: String,
    val createdAt: String,
    val updatedAt: String,
    /** In stored order (tree order when saved by the app). */
    val items: List<ItemRecord>,
) {
    fun toCheckIn() = CheckIn(
        id = id,
        date = date,
        createdAt = createdAt,
        reflection = reflection,
        items = items.associate { it.areaId to Item(it.score?.toDouble(), it.importance, it.note) },
    )
}

/** Everything stored on the device. [exportedAt] is set when read from an export file. */
data class LibraryData(
    val areas: List<AreaRecord>,
    val checkIns: List<CheckInRecord>,
    val exportedAt: String? = null,
)

/** Current time as an ISO 8601 UTC timestamp with a `Z` (millisecond precision, like JavaScript). */
fun nowTimestamp(): String = Instant.now().truncatedTo(ChronoUnit.MILLIS).toString()

private val nameCollator: Collator = Collator.getInstance(Locale.ROOT)

private val siblingOrder = Comparator<AreaRecord> { a, b ->
    a.sortOrder.compareTo(b.sortOrder).takeIf { it != 0 }
        ?: nameCollator.compare(a.name, b.name).takeIf { it != 0 }
        ?: a.id.compareTo(b.id)
}

/**
 * All areas (archived included) in tree order: depth first, siblings by sortOrder, name, id.
 * Areas whose parent is missing count as top level; areas caught in a cycle are appended at the end.
 */
fun treeOrder(areas: List<AreaRecord>): List<AreaRecord> {
    val ids = areas.mapTo(HashSet()) { it.id }
    val kids = areas.groupBy { a -> a.parentId?.takeIf { it in ids && it != a.id } }
        .mapValues { (_, v) -> v.sortedWith(siblingOrder) }
    val out = ArrayList<AreaRecord>(areas.size)
    val seen = HashSet<String>()
    fun walk(parent: String?) {
        for (a in kids[parent].orEmpty()) {
            if (seen.add(a.id)) {
                out += a
                walk(a.id)
            }
        }
    }
    walk(null)
    if (out.size < areas.size) out += areas.filter { it.id !in seen }.sortedWith(siblingOrder)
    return out
}

/** Check-ins in date order (then createdAt, then id). */
fun dateOrder(checkIns: List<CheckInRecord>): List<CheckInRecord> =
    checkIns.sortedWith(compareBy<CheckInRecord>({ it.date }, { it.createdAt }, { it.id }))
