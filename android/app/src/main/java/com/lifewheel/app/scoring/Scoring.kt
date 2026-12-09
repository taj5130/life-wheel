package com.lifewheel.app.scoring

import java.text.Collator
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

// Pure Kotlin port of spec/reference/scoring.mjs. No Android dependencies.
// Every function must give the same results as the reference on spec/scoring-cases.json.

data class Area(
    val id: String,
    val parentId: String?,
    val name: String,
    val sortOrder: Int,
    val defaultImportance: Int,
    val archived: Boolean = false,
)

data class Item(val score: Double?, val importance: Int, val note: String? = null)

data class CheckIn(
    val id: String,
    /** Calendar date "YYYY-MM-DD". */
    val date: String,
    /** ISO timestamp, compared as a string (same as the reference). */
    val createdAt: String,
    val reflection: String,
    val items: Map<String, Item>,
)

private const val MAX_DEPTH = 40

private val nameCollator: Collator = Collator.getInstance(Locale.ROOT)

class Tree(allAreas: List<Area>) {
    val areas: List<Area> = allAreas
        .filter { !it.archived }
        .sortedWith { a, b ->
            a.sortOrder.compareTo(b.sortOrder).takeIf { it != 0 }
                ?: nameCollator.compare(a.name, b.name).takeIf { it != 0 }
                ?: if (a.id < b.id) -1 else 1
        }
    val byId: Map<String, Area> = areas.associateBy { it.id }
    private val kids: Map<String?, List<Area>> = areas.groupBy { a ->
        if (a.parentId != null && byId.containsKey(a.parentId)) a.parentId else null
    }
    val tops: List<Area> get() = kids[null] ?: emptyList()
    fun kidsOf(id: String): List<Area> = kids[id] ?: emptyList()
    fun parentOf(a: Area): Area? = a.parentId?.let { byId[it] }
    fun hasKids(id: String): Boolean = kidsOf(id).isNotEmpty()
}

data class Leaf(val area: Area, val share: Double)

data class Drag(val leafId: String, val score: Double, val weightedGap: Double)

data class FocusRow(
    val areaId: String,
    val score: Double?,
    val importance: Int,
    val priority: Double,
    val scoreChange: Double?,
    val importanceChange: Int,
    val drag: Drag?,
    val hot: Boolean,
)

sealed interface Insight {
    val areaId: String

    data class LowImportanceHighScore(override val areaId: String, val score: Double, val importance: Int) : Insight

    data class ImportanceRoseScoreDidNot(
        override val areaId: String,
        val fromImportance: Int,
        val toImportance: Int,
        val fromScore: Double,
        val toScore: Double,
    ) : Insight
}

/** JavaScript Math.round: halves round towards +infinity. */
internal fun jsRound(v: Double): Double = floor(v + 0.5)

object Scoring {

    fun sortCheckIns(list: List<CheckIn>): List<CheckIn> =
        list.sortedWith(compareBy<CheckIn> { it.date }.thenBy { it.createdAt })

    fun importance(c: CheckIn?, a: Area): Int {
        val v = c?.items?.get(a.id)?.importance ?: return a.defaultImportance
        return max(0, min(5, v))
    }

    private fun raw(c: CheckIn?, a: Area): Double? = c?.items?.get(a.id)?.score

    /** First non-null stored score walking from [a] up through its ancestors. */
    fun inherited(t: Tree, c: CheckIn?, a: Area): Double? {
        var n: Area? = a
        var i = 0
        while (n != null && i++ < MAX_DEPTH) {
            raw(c, n)?.let { return it }
            n = t.parentOf(n)
        }
        return null
    }

    fun liveKids(t: Tree, c: CheckIn?, a: Area): List<Area> = t.kidsOf(a.id).filter { importance(c, it) > 0 }

    fun score(t: Tree, c: CheckIn?, a: Area?, depth: Int = 0): Double? {
        if (c == null || a == null || depth > MAX_DEPTH) return null
        if (t.kidsOf(a.id).isEmpty()) return inherited(t, c, a)
        var w = 0.0
        var s = 0.0
        for (k in liveKids(t, c, a)) {
            val v = score(t, c, k, depth + 1)
            if (v != null) {
                val q = importance(c, k)
                w += q
                s += q * v
            }
        }
        return if (w != 0.0) s / w else raw(c, a)
    }

    fun overall(t: Tree, c: CheckIn?): Double? {
        if (c == null) return null
        var w = 0.0
        var s = 0.0
        for (a in t.tops) {
            val v = score(t, c, a)
            val q = importance(c, a)
            if (v != null && q > 0) {
                w += q
                s += q * v
            }
        }
        return if (w != 0.0) s / w else null
    }

    /** Bottom-level areas under [a], each with its share of a's wedge (shares sum to 1). */
    fun leaves(t: Tree, c: CheckIn?, a: Area, share: Double = 1.0, depth: Int = 0): List<Leaf> {
        val k = if (depth < MAX_DEPTH) liveKids(t, c, a) else emptyList()
        if (k.isEmpty()) return listOf(Leaf(a, share))
        val total = k.sumOf { importance(c, it) }.toDouble()
        return k.flatMap { leaves(t, c, it, share * importance(c, it) / total, depth + 1) }
    }

    fun nHot(n: Int): Int = min(3, ceil(n / 3.0).toInt())

    fun scopeAreas(t: Tree, scopeId: String?): List<Area> = if (scopeId != null) t.kidsOf(scopeId) else t.tops

    fun focus(t: Tree, c: CheckIn?, prev: CheckIn?, scopeId: String? = null): List<FocusRow> {
        val list = scopeAreas(t, scopeId)
        val rows = list.map { a ->
            val s = score(t, c, a)
            val w = importance(c, a)
            val gap = if (s == null) 0.0 else max(0.0, 10 - s)
            var drag: Drag? = null
            if (liveKids(t, c, a).isNotEmpty()) {
                for (l in leaves(t, c, a)) {
                    val v = score(t, c, l.area) ?: continue
                    val g = l.share * (10 - v)
                    if (g > 0 && (drag == null || g > drag.weightedGap)) drag = Drag(l.area.id, v, g)
                }
            }
            val ps = score(t, prev, a)
            FocusRow(
                areaId = a.id,
                score = s,
                importance = w,
                priority = w * gap,
                scoreChange = if (s != null && ps != null) s - ps else null,
                importanceChange = if (prev != null) w - importance(prev, a) else 0,
                drag = drag,
                hot = false,
            )
        }
        val order = list.withIndex().associate { it.value.id to it.index }
        val sorted = rows.sortedWith { x, y ->
            y.priority.compareTo(x.priority).takeIf { it != 0 }
                ?: y.importance.compareTo(x.importance).takeIf { it != 0 }
                ?: order.getValue(x.areaId).compareTo(order.getValue(y.areaId))
        }
        val n = nHot(sorted.size)
        return sorted.mapIndexed { i, r -> r.copy(hot = i < n && r.priority > 0) }
    }

    fun insights(t: Tree, c: CheckIn?, prev: CheckIn?, scopeId: String? = null): List<Insight> {
        val out = mutableListOf<Insight>()
        if (c == null) return out
        for (a in scopeAreas(t, scopeId)) {
            val s = score(t, c, a) ?: continue
            val w = importance(c, a)
            if (w <= 2 && s >= 8) out += Insight.LowImportanceHighScore(a.id, s, w)
            if (prev != null) {
                val pw = importance(prev, a)
                val ps = score(t, prev, a)
                if (w > pw && ps != null && s <= ps) out += Insight.ImportanceRoseScoreDidNot(a.id, pw, w, ps, s)
            }
        }
        return out
    }

    /** The check-in immediately before [c] in [sorted] (sorted by [sortCheckIns]). */
    fun previousOf(sorted: List<CheckIn>, c: CheckIn?): CheckIn? {
        if (c == null) return null
        val i = sorted.indexOfFirst { it.id == c.id }
        return if (i > 0) sorted[i - 1] else null
    }
}

/** Display rules (spec 3.11). */
object Fmt {
    /** Area scores: one decimal, trailing ".0" dropped. */
    fun area(v: Double?): String {
        if (v == null) return "–"
        val r = jsRound(v * 10) / 10
        return if (r == floor(r)) r.toLong().toString() else String.format(Locale.US, "%.1f", r)
    }

    /** Overall and history scores: always one decimal. */
    fun one(v: Double?): String = if (v == null) "–" else String.format(Locale.US, "%.1f", jsRound(v * 10) / 10)

    /** Signed change, e.g. "+0.4" / "−1.2"; null when it rounds to 0. */
    fun change(d: Double?, oneDecimal: Boolean = false): String? {
        if (d == null) return null
        val r = jsRound(d * 10) / 10
        if (r == 0.0) return null
        val body = if (oneDecimal) String.format(Locale.US, "%.1f", kotlin.math.abs(r)) else area(kotlin.math.abs(r))
        return (if (r > 0) "+" else "−") + body
    }
}
