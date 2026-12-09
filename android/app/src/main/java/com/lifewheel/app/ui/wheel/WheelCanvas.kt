package com.lifewheel.app.ui.wheel

import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Fmt
import com.lifewheel.app.scoring.Scoring
import com.lifewheel.app.scoring.Tree
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwColors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

data class WheelSlice(val name: String, val share: Double, val score: Double?)

data class WheelWedge(
    val area: Area,
    val importance: Int,
    val score: Double?,
    val prevScore: Double?,
    val hot: Boolean,
    val hasKids: Boolean,
    val slices: List<WheelSlice>,
)

data class WheelModel(
    val wedges: List<WheelWedge>,
    /** Areas in scope left off at importance 0. */
    val zero: List<Area>,
    val center: Double?,
    val scopeEmpty: Boolean,
)

/** Builds the wheel for one level (children of [rootId], or the top level) at check-in [c]. */
fun buildWheel(t: Tree, c: CheckIn?, prev: CheckIn?, rootId: String?): WheelModel {
    val scope = Scoring.scopeAreas(t, rootId)
    val focus = Scoring.focus(t, c, prev, rootId)
    val hot = focus.filter { it.hot }.map { it.areaId }.toSet()
    val visible = scope.filter { Scoring.importance(c, it) > 0 }
    val wedges = visible.map { a ->
        WheelWedge(
            area = a,
            importance = Scoring.importance(c, a),
            score = Scoring.score(t, c, a),
            prevScore = Scoring.score(t, prev, a),
            hot = a.id in hot,
            hasKids = t.hasKids(a.id),
            slices = Scoring.leaves(t, c, a).map { l ->
                val path = generateSequence(l.area) { x -> t.parentOf(x)?.takeIf { x.id != a.id } }
                    .toList().reversed().map { it.name }
                WheelSlice(path.joinToString(" › "), l.share, Scoring.score(t, c, l.area))
            },
        )
    }
    val center = if (rootId != null) Scoring.score(t, c, t.byId[rootId]) else Scoring.overall(t, c)
    return WheelModel(wedges, scope.filter { Scoring.importance(c, it) == 0 }, center, scope.isEmpty())
}

private const val GRID_STEPS = 5

private fun reducedMotion(context: android.content.Context): Boolean = try {
    Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
} catch (e: Exception) {
    false
}

/**
 * The life wheel (spec section 5): square, wedges clockwise from 12 o'clock with angle ∝ importance,
 * one filled sector per leaf slice with radius ∝ score. Tap a wedge with sub-areas to drill in.
 */
@Composable
fun LifeWheel(
    model: WheelModel,
    modifier: Modifier = Modifier,
    animate: Boolean = true,
    maxHeight: Dp = 520.dp,
    onDrill: (String) -> Unit = {},
) {
    val context = LocalContext.current
    val colors = Lw.colors
    val measurer = rememberTextMeasurer()
    // Grow from 30% once, on first appearance (kept across tab switches); off with reduced motion.
    var played by rememberSaveable { mutableStateOf(false) }
    val animateNow = animate && !played && !reducedMotion(context)
    val grow = remember { Animatable(if (animateNow) 0.3f else 1f) }
    LaunchedEffect(Unit) {
        if (animateNow) grow.animateTo(1f, tween(700, easing = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)))
        played = true
    }
    val description = remember(model) {
        if (model.wedges.isEmpty()) "Life wheel: nothing to show yet"
        else "Life wheel, overall ${Fmt.one(model.center)}. " + model.wedges.joinToString("; ") { w ->
            "${w.area.name} ${Fmt.area(w.score)}, importance ${w.importance}" + (if (w.hot) ", focus" else "") +
                (if (w.hasKids) ", has sub-areas" else "")
        }
    }
    BoxWithConstraints(modifier.fillMaxWidth()) {
        // Square per spec; when the radius is limited by the width (label room), drop the empty
        // band above and below so the wheel keeps the same R without wasted space.
        val side = min(maxWidth.value, maxHeight.value)
        val narrow = maxWidth.value < 520f
        val lab = if (!narrow) 128f else if (model.wedges.size <= 4) 100f else 56f
        val r = max(70f, maxWidth.value / 2 - lab)
        // 38dp above and below the rim: room for a two-line label at 12 and 6 o'clock.
        val height = min(side, 2 * r + 76f).dp
        Canvas(
            Modifier
                .fillMaxWidth()
                .height(height)
                .semantics {
                    contentDescription = description
                    customActions = model.wedges.filter { it.hasKids }.map { w ->
                        CustomAccessibilityAction("Open ${w.area.name}") { onDrill(w.area.id); true }
                    }
                }
                .pointerInput(model) {
                    detectTapGestures { p ->
                        val g = geometry(size.width.toFloat(), size.height.toFloat(), density, model.wedges.size)
                        val dx = p.x - g.cx
                        val dy = p.y - g.cy
                        val r = hypot(dx, dy)
                        if (r < g.r0 * 0.6f || r > g.R + g.labelRoom) return@detectTapGestures
                        var theta = atan2(dy, dx) + PI / 2
                        if (theta < 0) theta += 2 * PI
                        val tw = model.wedges.sumOf { it.importance }.toDouble()
                        var a = 0.0
                        for (w in model.wedges) {
                            val span = 2 * PI * w.importance / tw
                            if (theta >= a && theta < a + span) {
                                if (w.hasKids) onDrill(w.area.id)
                                break
                            }
                            a += span
                        }
                    }
                },
        ) {
            drawWheel(model, colors, measurer, grow.value)
        }
    }
}

/** One line of a wedge label; [score] = the bold score follows the text on this line. */
internal data class LabelLine(val text: String, val score: Boolean)

/**
 * Fits "name score" into [room] px like the web wheel: one line if it fits, else the name wraps over
 * two lines (by words, truncating with "…" only what still doesn't fit), with the score after the
 * last line, or on a line of its own. [width] measures a line (text plus score when asked).
 */
internal fun labelLines(name: String, room: Float, width: (String, Boolean) -> Float): List<LabelLine> {
    if (width(name, true) <= room) return listOf(LabelLine(name, true))
    val words = name.trim().split(Regex("\\s+"))
    val lines = mutableListOf<String>()
    var cur = ""
    for (w in words) {
        val next = if (cur.isEmpty()) w else "$cur $w"
        if (cur.isEmpty() || width(next, false) <= room) cur = next else {
            lines += cur
            cur = w
        }
    }
    if (cur.isNotEmpty()) lines += cur
    fun fit(s: String): String {
        if (width(s, false) <= room) return s
        var t = s
        while (t.length > 1 && width(t.trimEnd() + "…", false) > room) t = t.dropLast(1)
        return t.trimEnd() + "…"
    }
    val out = lines.take(2).toMutableList()
    if (lines.size > 2) out[1] = lines.drop(1).joinToString(" ")
    val fitted = out.map(::fit)
    val last = fitted.last()
    return if (width(last, true) <= room) {
        fitted.dropLast(1).map { LabelLine(it, false) } + LabelLine(last, true)
    } else {
        fitted.map { LabelLine(it, false) } + LabelLine("", true)
    }
}

private class Geometry(val cx: Float, val cy: Float, val R: Float, val r0: Float, val labelRoom: Float, val narrow: Boolean)

private fun geometry(w: Float, h: Float, density: Float, wedges: Int): Geometry {
    val narrow = w / density < 520f
    val lab = (if (!narrow) 128f else if (wedges <= 4) 100f else 56f) * density
    val r = max(70f * density, min(w / 2 - lab, h / 2 - 30f * density))
    return Geometry(w / 2, h / 2, r, r * 0.25f, lab, narrow)
}

private fun DrawScope.sector(ri: Float, ro: Float, a0: Double, a1: Double, cx: Float, cy: Float): Path {
    val start = Math.toDegrees(a0).toFloat()
    val sweep = Math.toDegrees(a1 - a0).toFloat()
    return Path().apply {
        moveTo(cx + ri * cos(a0).toFloat(), cy + ri * sin(a0).toFloat())
        lineTo(cx + ro * cos(a0).toFloat(), cy + ro * sin(a0).toFloat())
        arcTo(Rect(cx - ro, cy - ro, cx + ro, cy + ro), start, sweep, false)
        lineTo(cx + ri * cos(a1).toFloat(), cy + ri * sin(a1).toFloat())
        arcTo(Rect(cx - ri, cy - ri, cx + ri, cy + ri), start + sweep, -sweep, false)
        close()
    }
}

private fun DrawScope.drawWheel(model: WheelModel, c: LwColors, measurer: TextMeasurer, grow: Float) {
    val g = geometry(size.width, size.height, density, model.wedges.size)
    val (cx, cy, bigR, r0) = listOf(g.cx, g.cy, g.R, g.r0)
    fun rad(v: Double) = r0 + (bigR - r0) * (v.coerceIn(0.0, 10.0) / 10.0).toFloat()

    for (i in 1..GRID_STEPS) {
        drawCircle(c.line, radius = rad(i * 2.0), center = Offset(cx, cy), style = Stroke(1.dp.toPx()))
    }

    val labelStyle = TextStyle(fontSize = if (g.narrow) 13.sp else 14.sp, color = c.ink)
    val tw = model.wedges.sumOf { it.importance }.toDouble().takeIf { it > 0 } ?: 1.0
    var a = -PI / 2
    val petalAlpha = ((grow - 0.3f) / 0.7f).coerceIn(0f, 1f)
    for (w in model.wedges) {
        val span = 2 * PI * w.importance / tw
        val gp = min(0.025, span * 0.08)
        val a0 = a + gp
        val a1 = a + span - gp
        val m = a + span / 2
        a += span

        drawPath(sector(r0, bigR, a0, a1, cx, cy), c.pet.copy(alpha = 0.07f))

        val fill = if (w.hot) c.acc else c.pet
        var b = a0
        for (s in w.slices) {
            val sub = (a1 - a0) * s.share
            val gk = min(0.007, sub * 0.12)
            val ls = s.score
            if (sub > 0 && ls != null && ls > 0) {
                val s0 = b + if (b > a0) gk else 0.0
                val s1 = b + sub - if (b + sub < a1 - 1e-6) gk else 0.0
                drawPath(sector(r0 * grow, rad(ls) * grow, s0, s1, cx, cy), fill, alpha = petalAlpha)
            }
            b += sub
        }

        w.prevScore?.let { ps ->
            val r = rad(ps)
            drawArc(
                color = c.ink.copy(alpha = 0.4f),
                startAngle = Math.toDegrees(a0).toFloat(),
                sweepAngle = Math.toDegrees(a1 - a0).toFloat(),
                useCenter = false,
                topLeft = Offset(cx - r, cy - r),
                size = androidx.compose.ui.geometry.Size(2 * r, 2 * r),
                style = Stroke(1.5.dp.toPx()),
            )
        }

        // Label outside at the mid-angle, R + 10 away: name and score in bold; the name wraps onto
        // a second line when it doesn't fit beside the wheel (truncated with "…" only past that).
        val cs = cos(m).toFloat()
        val sn = sin(m).toFloat()
        val anchor = if (abs(cs) < 0.25f) TextAlign.Center else if (cs > 0) TextAlign.Start else TextAlign.End
        val lx = cx + (bigR + 10.dp.toPx()) * cs
        val ly = cy + (bigR + 10.dp.toPx()) * sn
        val sv = Fmt.area(w.score)
        val room = when (anchor) {
            TextAlign.Center -> min(size.width - 8.dp.toPx(), 2 * min(lx, size.width - lx) - 8.dp.toPx())
            TextAlign.Start -> size.width - lx - 4.dp.toPx()
            else -> lx - 4.dp.toPx()
        }
        fun line(text: String, score: Boolean, halo: Boolean): AnnotatedString = buildAnnotatedString {
            withStyle(SpanStyle(color = if (halo) c.bg else c.ink)) { append(text) }
            if (score) {
                if (text.isNotEmpty()) append(" ")
                withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = if (halo) c.bg else if (w.hot) c.acc else c.ink)) { append(sv) }
            }
        }
        val lines = labelLines(w.area.name, room) { text, score -> measurer.measure(line(text, score, false), labelStyle, softWrap = false).size.width.toFloat() }
        val lineH = labelStyle.fontSize.toPx() + 3.dp.toPx()
        val blockH = lines.size * lineH
        val top = when {
            sn > 0.6f -> ly
            sn < -0.6f -> ly - blockH
            else -> ly - blockH / 2
        }
        lines.forEachIndexed { i, ln ->
            val layout = measurer.measure(line(ln.text, ln.score, false), labelStyle, softWrap = false)
            val tw2 = layout.size.width.toFloat()
            val left = when (anchor) {
                TextAlign.Center -> lx - tw2 / 2
                TextAlign.Start -> lx
                else -> lx - tw2
            }.coerceIn(2f, max(2f, size.width - tw2 - 2f))
            // Centre each line's glyph box in its line slot.
            val y = top + i * lineH + (lineH - layout.size.height) / 2
            val halo = measurer.measure(line(ln.text, ln.score, true), labelStyle, softWrap = false)
            drawText(halo, topLeft = Offset(left, y), drawStyle = Stroke(width = 4.dp.toPx()))
            drawText(layout, topLeft = Offset(left, y))
        }
    }

    if (model.wedges.isNotEmpty()) {
        drawCircle(c.bg, radius = r0 - 2.dp.toPx(), center = Offset(cx, cy))
        val showSub = r0 >= 60.dp.toPx()
        val fontPx = min(34.sp.toPx(), r0 * 0.55f)
        val big = measurer.measure(
            Fmt.one(model.center),
            TextStyle(fontSize = (fontPx / density / fontScale).sp, fontWeight = FontWeight.Bold, color = c.ink),
        )
        val sub = measurer.measure("weighted", TextStyle(fontSize = 13.sp, color = c.mut))
        val total = big.size.height + if (showSub) sub.size.height - 4.dp.toPx() else 0f
        val top = cy - total / 2
        drawText(big, topLeft = Offset(cx - big.size.width / 2f, top))
        if (showSub) drawText(sub, topLeft = Offset(cx - sub.size.width / 2f, top + big.size.height - 4.dp.toPx()))
    } else {
        val msg = if (model.scopeEmpty) "Add an area to start" else "Everything here is at importance 0"
        val t = measurer.measure(msg, TextStyle(fontSize = 13.sp, color = c.mut))
        drawText(t, topLeft = Offset(cx - t.size.width / 2f, cy - t.size.height / 2f))
    }
}
