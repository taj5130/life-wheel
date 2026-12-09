package com.lifewheel.app.scoring

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import kotlin.math.abs

/**
 * Checks the Kotlin scoring port against spec/scoring-cases.json (read from the repository, not copied).
 */
class ScoringCasesTest {

    private fun casesFile(): File {
        val candidates = mutableListOf<File>()
        System.getProperty("lifewheel.repoRoot")?.let { candidates += File(it, "spec/scoring-cases.json") }
        // Walk up from the working directory (android/app when run by Gradle).
        var dir: File? = File(System.getProperty("user.dir") ?: ".").absoluteFile
        while (dir != null) {
            candidates += File(dir, "spec/scoring-cases.json")
            dir = dir.parentFile
        }
        return candidates.firstOrNull { it.isFile }
            ?: error("spec/scoring-cases.json not found; looked in:\n" + candidates.joinToString("\n"))
    }

    private val root: JsonObject by lazy { Json.parseToJsonElement(casesFile().readText()).jsonObject }
    private val tol: Double by lazy { root["tolerance"]!!.jsonPrimitive.double }

    private fun JsonElement?.dbl(): Double? = if (this == null || this is JsonNull) null else jsonPrimitive.double
    private fun JsonElement?.str(): String? = if (this == null || this is JsonNull) null else jsonPrimitive.content

    private fun near(msg: String, expected: Double?, actual: Double?) {
        if (expected == null) {
            assertNull("$msg: expected null, got $actual", actual)
            return
        }
        if (actual == null) fail("$msg: expected $expected, got null")
        assertTrue("$msg: expected $expected, got $actual", abs(expected - actual!!) <= tol)
    }

    private fun parseAreas(arr: JsonArray) = arr.map { e ->
        val o = e.jsonObject
        Area(
            id = o["id"].str()!!,
            parentId = o["parentId"].str(),
            name = o["name"].str()!!,
            sortOrder = o["sortOrder"]!!.jsonPrimitive.int,
            defaultImportance = o["defaultImportance"]!!.jsonPrimitive.int,
            archived = o["archived"]!!.jsonPrimitive.boolean,
        )
    }

    private fun parseCheckIns(arr: JsonArray) = arr.map { e ->
        val o = e.jsonObject
        CheckIn(
            id = o["id"].str()!!,
            date = o["date"].str()!!,
            createdAt = o["createdAt"].str()!!,
            reflection = o["reflection"].str() ?: "",
            items = o["items"]!!.jsonObject.mapValues { (_, v) ->
                val it = v.jsonObject
                Item(it["score"].dbl(), it["importance"]!!.jsonPrimitive.int, it["note"].str())
            },
        )
    }

    @Test
    fun allCasesMatchReference() {
        val cases = root["cases"]!!.jsonArray
        assertTrue("no cases", cases.isNotEmpty())
        var checks = 0
        for (caseEl in cases) {
            val case = caseEl.jsonObject
            val name = case["name"].str()
            val t = Tree(parseAreas(case["areas"]!!.jsonArray))
            val byId = parseCheckIns(case["checkIns"]!!.jsonArray)
            val sorted = Scoring.sortCheckIns(byId)
            val expect = case["expect"]!!.jsonObject

            assertEquals("$name order", expect["checkInOrder"]!!.jsonArray.map { it.str() }, sorted.map { it.id })

            for (pEl in expect["perCheckIn"]!!.jsonArray) {
                val p = pEl.jsonObject
                val c = sorted.first { it.id == p["checkInId"].str() }
                val prev = Scoring.previousOf(sorted, c)
                val ctx = "$name / ${c.id}"
                assertEquals("$ctx previous", p["previousId"].str(), prev?.id)

                near("$ctx overall", p["overall"].dbl(), Scoring.overall(t, c)); checks++

                val scores = p["scores"]!!.jsonObject
                assertEquals("$ctx score keys", scores.keys, t.areas.map { it.id }.toSet())
                for ((id, v) in scores) {
                    near("$ctx score $id", v.dbl(), Scoring.score(t, c, t.byId[id])); checks++
                }

                val slices = p["slices"]!!.jsonObject
                assertEquals("$ctx slice keys", slices.keys.toList(), t.tops.map { it.id })
                for ((topId, arr) in slices) {
                    val got = Scoring.leaves(t, c, t.byId.getValue(topId))
                    val exp = arr.jsonArray
                    assertEquals("$ctx slices $topId count", exp.size, got.size)
                    exp.forEachIndexed { i, pair ->
                        assertEquals("$ctx slice $topId[$i] id", pair.jsonArray[0].str(), got[i].area.id)
                        near("$ctx slice $topId[$i] share", pair.jsonArray[1].dbl(), got[i].share); checks++
                    }
                }

                for (fEl in p["focus"]!!.jsonArray) {
                    val f = fEl.jsonObject
                    val scope = f["scope"].str()
                    val fctx = "$ctx focus[${scope ?: "top"}]"
                    val rows = Scoring.focus(t, c, prev, scope)
                    val exp = f["rows"]!!.jsonArray
                    assertEquals("$fctx order", exp.map { it.jsonObject["areaId"].str() }, rows.map { it.areaId })
                    exp.forEachIndexed { i, rEl ->
                        val r = rEl.jsonObject
                        val g = rows[i]
                        val rc = "$fctx ${g.areaId}"
                        near("$rc score", r["score"].dbl(), g.score)
                        assertEquals("$rc importance", r["importance"]!!.jsonPrimitive.int, g.importance)
                        near("$rc priority", r["priority"].dbl(), g.priority)
                        near("$rc scoreChange", r["scoreChange"].dbl(), g.scoreChange)
                        assertEquals("$rc importanceChange", r["importanceChange"]!!.jsonPrimitive.int, g.importanceChange)
                        assertEquals("$rc hot", r["hot"]!!.jsonPrimitive.boolean, g.hot)
                        val d = r["drag"]
                        if (d == null || d is JsonNull) {
                            assertNull("$rc drag", g.drag)
                        } else {
                            val dragObj = d.jsonObject
                            val gd = g.drag ?: error("$rc drag: expected ${dragObj["leafId"]}, got null")
                            assertEquals("$rc drag leaf", dragObj["leafId"].str(), gd.leafId)
                            near("$rc drag score", dragObj["score"].dbl(), gd.score)
                            near("$rc drag gap", dragObj["weightedGap"].dbl(), gd.weightedGap)
                        }
                        checks++
                    }

                    val gotIns = Scoring.insights(t, c, prev, scope)
                    val expIns = f["insights"]!!.jsonArray
                    assertEquals("$fctx insights count", expIns.size, gotIns.size)
                    expIns.forEachIndexed { i, iEl ->
                        val e = iEl.jsonObject
                        val g = gotIns[i]
                        val ic = "$fctx insight[$i]"
                        assertEquals("$ic area", e["areaId"].str(), g.areaId)
                        when (e["kind"].str()) {
                            "lowImportanceHighScore" -> {
                                g as? Insight.LowImportanceHighScore ?: fail("$ic kind: got $g")
                                g as Insight.LowImportanceHighScore
                                near("$ic score", e["score"].dbl(), g.score)
                                assertEquals("$ic importance", e["importance"]!!.jsonPrimitive.int, g.importance)
                            }
                            "importanceRoseScoreDidNot" -> {
                                g as? Insight.ImportanceRoseScoreDidNot ?: fail("$ic kind: got $g")
                                g as Insight.ImportanceRoseScoreDidNot
                                assertEquals("$ic from imp", e["fromImportance"]!!.jsonPrimitive.int, g.fromImportance)
                                assertEquals("$ic to imp", e["toImportance"]!!.jsonPrimitive.int, g.toImportance)
                                near("$ic from score", e["fromScore"].dbl(), g.fromScore)
                                near("$ic to score", e["toScore"].dbl(), g.toScore)
                            }
                            else -> fail("$ic unknown kind ${e["kind"]}")
                        }
                        checks++
                    }
                }
            }
        }
        println("scoring-cases.json: ${cases.size} cases, $checks checks passed")
    }

    @Test
    fun displayFormatting() {
        assertEquals("6", Fmt.area(6.0))
        assertEquals("5.1", Fmt.area(5.1))
        assertEquals("4.9", Fmt.area(4.892857))
        assertEquals("–", Fmt.area(null))
        assertEquals("5.6", Fmt.one(5.6))
        assertEquals("6.0", Fmt.one(6.0))
        assertEquals("+0.4", Fmt.change(0.4, oneDecimal = true))
        assertEquals("−1", Fmt.change(-1.0))
        assertNull(Fmt.change(0.01))
    }
}
