package com.lifewheel.app.backup

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.ResolverStyle

/** Import was rejected; [message] is the exact text from spec/export-format.md, shown to the person. */
class ImportException(message: String) : Exception(message)

/**
 * The export file, version 1 (spec/export-format.md). Pure Kotlin, no Android imports.
 *
 * [encode] writes keys in the spec's order, areas in tree order and check-ins in date order,
 * pretty-printed with 2 spaces. [decode] validates the whole file and throws [ImportException] with
 * the message for the first rule (in the spec's table order) that fails.
 */
object ExportFormat {
    const val FORMAT = "life-wheel"
    const val VERSION = 1

    const val NOT_AN_EXPORT = "This isn't a Life Wheel export file."
    const val NEWER_VERSION = "This file is from a newer version of Life Wheel. Update the app and try again."
    const val BAD_ID = "The file is damaged: duplicate or missing id."
    const val NO_NAME = "The file is damaged: an area has no name."
    const val MISSING_PARENT = "The file is damaged: an area's parent is missing."
    const val BAD_IMPORTANCE = "The file is damaged: importance out of range."
    const val BAD_SCORE = "The file is damaged: score out of range."
    const val BAD_DATE = "The file is damaged: bad check-in date."
    const val MISSING_AREA = "The file is damaged: a check-in refers to a missing area."
    fun damaged(field: String) = "The file is damaged: $field."

    @OptIn(ExperimentalSerializationApi::class)
    private val pretty = Json { prettyPrint = true; prettyPrintIndent = "  " }

    /** "life-wheel-2026-12-09.json" for a local calendar date. */
    fun fileName(localDate: LocalDate) = "life-wheel-$localDate.json"

    // ------------------------------------------------------------------ write

    fun encode(data: LibraryData, exportedAt: String): String {
        val root = buildJsonObject {
            put("format", FORMAT)
            put("version", VERSION)
            put("exportedAt", exportedAt)
            put("areas", buildJsonArray {
                for (a in treeOrder(data.areas)) add(buildJsonObject {
                    put("id", a.id)
                    put("parentId", a.parentId)
                    put("name", a.name)
                    put("sortOrder", a.sortOrder)
                    put("defaultImportance", a.defaultImportance)
                    put("archivedAt", a.archivedAt)
                    put("createdAt", a.createdAt)
                    put("updatedAt", a.updatedAt)
                })
            })
            put("checkIns", buildJsonArray {
                for (c in dateOrder(data.checkIns)) add(buildJsonObject {
                    put("id", c.id)
                    put("date", c.date)
                    put("reflection", c.reflection)
                    put("createdAt", c.createdAt)
                    put("updatedAt", c.updatedAt)
                    put("items", buildJsonArray {
                        for (i in c.items) add(buildJsonObject {
                            put("areaId", i.areaId)
                            put("score", i.score)
                            put("importance", i.importance)
                            put("note", i.note)
                        })
                    })
                })
            })
        }
        return pretty.encodeToString(JsonElement.serializer(), root) + "\n"
    }

    // ------------------------------------------------------------------ read

    private val strictDate = DateTimeFormatter.ofPattern("uuuu-MM-dd").withResolverStyle(ResolverStyle.STRICT)
    private val dateShape = Regex("""\d{4}-\d{2}-\d{2}""")

    private fun fail(message: String): Nothing = throw ImportException(message)

    private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

    /** Integer value of a JSON number (5 and 5.0 both count, like JavaScript's Number.isInteger). */
    private fun JsonElement?.int(): Int? {
        val p = this as? JsonPrimitive ?: return null
        if (p.isString || p is JsonNull) return null
        val d = p.doubleOrNull ?: return null
        if (d != Math.floor(d) || d.isInfinite() || d < Int.MIN_VALUE || d > Int.MAX_VALUE) return null
        return d.toInt()
    }

    private fun isNull(e: JsonElement?) = e == null || e is JsonNull

    /**
     * Parses and validates an export file. [now] supplies timestamps when the file has neither
     * `createdAt` / `updatedAt` nor `exportedAt`.
     */
    fun decode(text: String, now: () -> String = ::nowTimestamp): LibraryData {
        val root = try {
            Json.parseToJsonElement(text.removePrefix("\uFEFF"))
        } catch (e: Exception) {
            fail(NOT_AN_EXPORT)
        } as? JsonObject ?: fail(NOT_AN_EXPORT)

        if (root["format"].str() != FORMAT) fail(NOT_AN_EXPORT)
        val version = (root["version"] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
        when {
            version == null -> fail(NOT_AN_EXPORT)
            version > VERSION -> fail(NEWER_VERSION)
            version != VERSION.toDouble() -> fail(NOT_AN_EXPORT)
        }

        val areas = root["areas"] as? JsonArray ?: fail(damaged("areas"))
        val checkIns = root["checkIns"] as? JsonArray ?: fail(damaged("checkIns"))
        val areaObjs = areas.map { it as? JsonObject ?: fail(BAD_ID) }
        val checkInObjs = checkIns.map { it as? JsonObject ?: fail(BAD_ID) }
        val itemObjs: List<List<JsonObject>> = checkInObjs.map { c ->
            val items = c["items"]
            when {
                isNull(items) -> emptyList()
                items is JsonArray -> items.map { it as? JsonObject ?: fail(damaged("items")) }
                else -> fail(damaged("items"))
            }
        }

        // Ids: non-empty strings of at most 64 characters, unique within their array.
        fun checkIds(objs: List<JsonObject>): List<String> {
            val seen = HashSet<String>()
            return objs.map { o ->
                val id = o["id"].str()
                if (id.isNullOrEmpty() || id.length > 64 || !seen.add(id)) fail(BAD_ID)
                id
            }
        }
        val areaIds = checkIds(areaObjs)
        checkIds(checkInObjs)

        // Names: 1-60 characters after trimming.
        val names = areaObjs.map { o ->
            val n = o["name"].str()?.trim() ?: fail(NO_NAME)
            if (n.isEmpty() || n.codePointCount(0, n.length) > 60) fail(NO_NAME)
            n
        }

        // Parents: null or another area in the file, with no cycles.
        val idSet = areaIds.toHashSet()
        val parents = areaObjs.mapIndexed { i, o ->
            val p = o["parentId"]
            if (isNull(p)) null
            else {
                val pid = p.str() ?: fail(MISSING_PARENT)
                if (pid == areaIds[i] || pid !in idSet) fail(MISSING_PARENT)
                pid
            }
        }
        val parentOf = areaIds.zip(parents).toMap()
        for (start in areaIds) {
            var steps = 0
            var cur = parentOf[start]
            while (cur != null) {
                if (cur == start || ++steps > areaIds.size) fail(MISSING_PARENT)
                cur = parentOf[cur]
            }
        }

        // Importance: integers 0-5 (area default and every item).
        val defaults = areaObjs.map { o -> o["defaultImportance"].int()?.takeIf { it in 0..5 } ?: fail(BAD_IMPORTANCE) }
        val importances = itemObjs.map { items ->
            items.map { o -> o["importance"].int()?.takeIf { it in 0..5 } ?: fail(BAD_IMPORTANCE) }
        }

        // Scores: null or integers 0-10.
        val scores = itemObjs.map { items ->
            items.map { o ->
                val s = o["score"]
                if (isNull(s)) null else s.int()?.takeIf { it in 0..10 } ?: fail(BAD_SCORE)
            }
        }

        // Dates: YYYY-MM-DD and a real calendar date.
        val dates = checkInObjs.map { o ->
            val d = o["date"].str() ?: fail(BAD_DATE)
            if (!dateShape.matches(d)) fail(BAD_DATE)
            try {
                LocalDate.parse(d, strictDate)
            } catch (e: Exception) {
                fail(BAD_DATE)
            }
            d
        }

        // Item areas exist in the file.
        val itemAreas = itemObjs.map { items ->
            items.map { o -> o["areaId"].str()?.takeIf { it in idSet } ?: fail(MISSING_AREA) }
        }

        // Valid. Build records, filling the lenient fields.
        val exportedAt = root["exportedAt"].str()
        val fallbackTime by lazy { exportedAt ?: now() }
        fun time(o: JsonObject, key: String) = o[key].str() ?: fallbackTime

        val areaRecords = areaObjs.mapIndexed { i, o ->
            AreaRecord(
                id = areaIds[i],
                parentId = parents[i],
                name = names[i],
                sortOrder = o["sortOrder"].int() ?: i,
                defaultImportance = defaults[i],
                archivedAt = o["archivedAt"].str(),
                createdAt = time(o, "createdAt"),
                updatedAt = time(o, "updatedAt"),
            )
        }
        val checkInRecords = checkInObjs.mapIndexed { i, o ->
            CheckInRecord(
                id = o["id"].str()!!,
                date = dates[i],
                reflection = o["reflection"].str() ?: "",
                createdAt = time(o, "createdAt"),
                updatedAt = time(o, "updatedAt"),
                items = itemObjs[i].mapIndexed { j, item ->
                    ItemRecord(itemAreas[i][j], scores[i][j], importances[i][j], item["note"].str())
                },
            )
        }
        return LibraryData(areaRecords, checkInRecords, exportedAt ?: fallbackTime)
    }
}
