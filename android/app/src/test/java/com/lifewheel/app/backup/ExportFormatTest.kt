package com.lifewheel.app.backup

import com.lifewheel.app.scoring.Scoring
import com.lifewheel.app.scoring.Tree
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test
import java.time.LocalDate

/** Export file v1 (spec/export-format.md) against spec/export-example.json, read in place. */
class ExportFormatTest {
    private val example: String by lazy { SpecFiles.exportExample() }
    private fun decodeExample() = ExportFormat.decode(example)

    // ------------------------------------------------------------------ the example file

    @Test
    fun importsTheExample() {
        val data = decodeExample()
        assertEquals("2026-12-09T18:30:00Z", data.exportedAt)
        assertEquals(14, data.areas.size)
        assertEquals(4, data.checkIns.size)
        assertEquals(listOf("Side project"), data.areas.filter { it.archivedAt != null }.map { it.name })

        val snap = Tree(data.areas.map { it.toArea() })
        val checkIns = Scoring.sortCheckIns(data.checkIns.map { it.toCheckIn() })
        assertEquals(listOf("2026-09-10", "2026-10-15", "2026-11-12", "2026-12-03"), checkIns.map { it.date })
        val overall = checkIns.map { Scoring.overall(snap, it)!! }
        listOf(5.41, 5.63, 5.84, 5.85).zip(overall).forEach { (want, got) -> assertEquals(want, got, 0.005) }
    }

    @Test
    fun exportOfTheImportedExampleIsByteForByteTheExample() {
        val data = decodeExample()
        assertEquals(example, ExportFormat.encode(data, exportedAt = data.exportedAt!!))
    }

    @Test
    fun acceptsAByteOrderMark() {
        assertEquals(14, ExportFormat.decode("\uFEFF" + example).areas.size)
    }

    @Test
    fun fileNameUsesTheLocalDate() {
        assertEquals("life-wheel-2026-12-09.json", ExportFormat.fileName(LocalDate.of(2026, 12, 9)))
    }

    // ------------------------------------------------------------------ round trip

    private val t = "2026-11-01T10:00:00.123Z"
    private val tricky = LibraryData(
        areas = listOf(
            // Deliberately not in tree order; the writer sorts, so compare after sorting.
            AreaRecord("b", "a", "Child \"quoted\" ✓", 1, 0, null, t, "2026-11-02T00:00:00Z"),
            AreaRecord("a", null, "Top & more", 0, 5, null, t, t),
            AreaRecord("c", "a", "Archived", 0, 2, "2026-11-05T08:00:00Z", t, t),
            AreaRecord("d", null, "Écrire 日本語", 1, 3, null, t, t),
        ),
        checkIns = listOf(
            CheckInRecord(
                "x", "2026-11-10", "Line one\nline two\t\"quoted\" \\ end", t, "2026-11-11T00:00:00Z",
                listOf(
                    ItemRecord("d", 0, 0, ""),
                    ItemRecord("a", null, 5, "Note with emoji 😀"),
                    ItemRecord("b", 10, 1, null),
                    ItemRecord("c", 7, 3, null),
                ),
            ),
            CheckInRecord("w", "2026-10-01", "", t, t, emptyList()),
        ),
        exportedAt = "2026-12-01T00:00:00Z",
    )

    @Test
    fun roundTripIsLossless() {
        val text = ExportFormat.encode(tricky, exportedAt = tricky.exportedAt!!)
        val back = ExportFormat.decode(text)
        assertEquals(tricky.exportedAt, back.exportedAt)
        assertEquals(treeOrder(tricky.areas), back.areas)
        assertEquals(dateOrder(tricky.checkIns), back.checkIns)
        // And writing it again gives the same file.
        assertEquals(text, ExportFormat.encode(back, exportedAt = back.exportedAt!!))
    }

    @Test
    fun lenientOnMissingOptionalFieldsAndExtraKeys() {
        val text = """
            {"format":"life-wheel","version":1,"exportedAt":"2026-12-09T18:30:00Z","extra":{"x":1},
             "areas":[{"id":"a","parentId":null,"name":"  Health  ","defaultImportance":4,"color":"red"},
                      {"id":"b","name":"Work","defaultImportance":2}],
             "checkIns":[{"id":"c","date":"2026-12-01","items":[{"areaId":"a","score":5.0,"importance":3}]}]}
        """.trimIndent()
        val d = ExportFormat.decode(text)
        assertEquals(AreaRecord("a", null, "Health", 0, 4, null, "2026-12-09T18:30:00Z", "2026-12-09T18:30:00Z"), d.areas[0])
        assertEquals(1, d.areas[1].sortOrder)
        val c = d.checkIns.single()
        assertEquals("", c.reflection)
        assertEquals("2026-12-09T18:30:00Z", c.createdAt)
        assertEquals(ItemRecord("a", 5, 3, null), c.items.single())
        assertNull(c.items.single().note)
    }

    // ------------------------------------------------------------------ validation

    private fun root(): JsonObject = Json.parseToJsonElement(example).jsonObject

    private fun JsonObject.with(key: String, value: JsonElement?) =
        JsonObject(if (value == null) this - key else this + (key to value))

    private fun JsonObject.withArea(i: Int, key: String, value: JsonElement?): JsonObject {
        val areas = this["areas"]!!.jsonArray.toMutableList()
        areas[i] = areas[i].jsonObject.with(key, value)
        return with("areas", JsonArray(areas))
    }

    private fun JsonObject.withCheckIn(i: Int, key: String, value: JsonElement?): JsonObject {
        val list = this["checkIns"]!!.jsonArray.toMutableList()
        list[i] = list[i].jsonObject.with(key, value)
        return with("checkIns", JsonArray(list))
    }

    private fun JsonObject.withItem(c: Int, i: Int, key: String, value: JsonElement?): JsonObject {
        val items = this["checkIns"]!!.jsonArray[c].jsonObject["items"]!!.jsonArray.toMutableList()
        items[i] = items[i].jsonObject.with(key, value)
        return withCheckIn(c, "items", JsonArray(items))
    }

    private fun areaId(i: Int) = root()["areas"]!!.jsonArray[i].jsonObject["id"]!!

    private fun rejects(message: String, text: String) {
        try {
            ExportFormat.decode(text)
            fail("expected \"$message\"")
        } catch (e: ImportException) {
            assertEquals(message, e.message)
        }
    }

    private fun rejects(message: String, json: JsonObject) = rejects(message, json.toString())

    private fun s(v: String) = JsonPrimitive(v)
    private fun n(v: Number) = JsonPrimitive(v)

    @Test
    fun notAnExport() {
        val m = "This isn't a Life Wheel export file."
        rejects(m, "")
        rejects(m, "not json")
        rejects(m, "[1, 2]")
        rejects(m, "\"life-wheel\"")
        rejects(m, root().with("format", null))
        rejects(m, root().with("format", s("something-else")))
        rejects(m, root().with("version", null))
        rejects(m, root().with("version", s("1")))
        rejects(m, root().with("version", n(0)))
    }

    @Test
    fun newerVersion() {
        rejects("This file is from a newer version of Life Wheel. Update the app and try again.", root().with("version", n(2)))
    }

    @Test
    fun arraysMissing() {
        rejects("The file is damaged: areas.", root().with("areas", null))
        rejects("The file is damaged: areas.", root().with("areas", JsonObject(emptyMap())))
        rejects("The file is damaged: checkIns.", root().with("checkIns", s("none")))
        rejects("The file is damaged: items.", root().withCheckIn(0, "items", s("none")))
    }

    @Test
    fun badIds() {
        val m = "The file is damaged: duplicate or missing id."
        rejects(m, root().withArea(1, "id", areaId(0)))
        rejects(m, root().withArea(0, "id", null))
        rejects(m, root().withArea(0, "id", s("")))
        rejects(m, root().withArea(0, "id", n(7)))
        rejects(m, root().withArea(0, "id", s("x".repeat(65))))
        rejects(m, root().withCheckIn(1, "id", root()["checkIns"]!!.jsonArray[0].jsonObject["id"]))
        rejects(m, root().withCheckIn(0, "id", null))
        rejects(m, root().with("areas", JsonArray(root()["areas"]!!.jsonArray + JsonPrimitive(3))))
    }

    @Test
    fun badNames() {
        val m = "The file is damaged: an area has no name."
        rejects(m, root().withArea(0, "name", null))
        rejects(m, root().withArea(0, "name", s("   ")))
        rejects(m, root().withArea(0, "name", s("x".repeat(61))))
        rejects(m, root().withArea(0, "name", JsonNull))
        // 60 characters after trimming is fine.
        ExportFormat.decode(root().withArea(0, "name", s("  " + "x".repeat(60) + "  ")).toString())
    }

    @Test
    fun badParents() {
        val m = "The file is damaged: an area's parent is missing."
        rejects(m, root().withArea(0, "parentId", s("nope")))
        rejects(m, root().withArea(0, "parentId", areaId(0)))
        // Health & body (0) under its own child Sleep (1): a cycle.
        rejects(m, root().withArea(0, "parentId", areaId(1)))
    }

    @Test
    fun badImportance() {
        val m = "The file is damaged: importance out of range."
        rejects(m, root().withArea(0, "defaultImportance", n(6)))
        rejects(m, root().withArea(0, "defaultImportance", n(-1)))
        rejects(m, root().withArea(0, "defaultImportance", null))
        rejects(m, root().withItem(0, 0, "importance", n(2.5)))
        rejects(m, root().withItem(0, 0, "importance", s("3")))
    }

    @Test
    fun badScores() {
        val m = "The file is damaged: score out of range."
        rejects(m, root().withItem(0, 2, "score", n(11)))
        rejects(m, root().withItem(0, 2, "score", n(-1)))
        rejects(m, root().withItem(0, 2, "score", n(4.5)))
        rejects(m, root().withItem(0, 2, "score", s("4")))
    }

    @Test
    fun badDates() {
        val m = "The file is damaged: bad check-in date."
        rejects(m, root().withCheckIn(0, "date", s("2026-02-30")))
        rejects(m, root().withCheckIn(0, "date", s("2026-9-10")))
        rejects(m, root().withCheckIn(0, "date", s("2026-09-10T00:00:00Z")))
        rejects(m, root().withCheckIn(0, "date", null))
    }

    @Test
    fun missingItemArea() {
        val m = "The file is damaged: a check-in refers to a missing area."
        rejects(m, root().withItem(0, 0, "areaId", s("gone")))
        rejects(m, root().withItem(0, 0, "areaId", null))
    }

    @Test
    fun reportsTheFirstRuleThatFails() {
        // Bad score and bad date: the score rule comes first in the spec's table.
        rejects("The file is damaged: score out of range.", root().withItem(0, 2, "score", n(11)).withCheckIn(1, "date", s("x")))
    }
}
