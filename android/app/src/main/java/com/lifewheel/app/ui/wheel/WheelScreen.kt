package com.lifewheel.app.ui.wheel

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.sp
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.FocusRow
import com.lifewheel.app.scoring.Fmt
import com.lifewheel.app.scoring.Insight
import com.lifewheel.app.scoring.Scoring
import com.lifewheel.app.scoring.Tree
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.LevelTrail
import com.lifewheel.app.ui.ScreenTitle
import com.lifewheel.app.ui.SectionTitle
import com.lifewheel.app.ui.fdate
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.CardShape
import com.lifewheel.app.ui.data.DataIcon
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType
import java.time.LocalDate
import java.time.temporal.ChronoUnit

private const val TOP = 3

@Composable
fun WheelScreen(vm: AppViewModel, onData: () -> Unit, animate: Boolean = true) {
    val d by vm.data.collectAsStateWithLifecycle()
    val viewingId by vm.viewingId.collectAsStateWithLifecycle()
    val root by vm.root.collectAsStateWithLifecycle()
    val c = d.checkIn(viewingId) ?: d.latest
    val prev = Scoring.previousOf(d.checkIns, c)
    val t = d.tree
    // Focus list: top 3 by default, rows expand in place; reset when the level changes.
    var showAll by rememberSaveable(root) { mutableStateOf(false) }
    var openRows by rememberSaveable(root) { mutableStateOf(setOf<String>()) }
    var insOpen by rememberSaveable(root) { mutableStateOf(false) }

    LazyColumn(Modifier.fillMaxSize()) {
        item { Header(vm, c, prev, d.checkIns.size, d.latest?.date, onData) }

        if (d.loading && !d.loaded) {
            item { Box(Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
            return@LazyColumn
        }
        d.error?.let { err ->
            item {
                Column(Modifier.padding(16.dp)) {
                    Text(err, color = Lw.colors.acc, style = LwType.body)
                    TextButton(onClick = vm::refresh, modifier = Modifier.heightIn(min = 48.dp)) { Text("Try again") }
                }
            }
            if (!d.loaded) return@LazyColumn
        }

        if (t.areas.isEmpty()) {
            item { EmptyAreas(vm) }
            return@LazyColumn
        }

        if (viewingId != null && c != null && c.id != d.latest?.id) {
            item {
                Row(
                    Modifier
                        .padding(horizontal = 16.dp, vertical = 4.dp)
                        .fillMaxWidth()
                        .background(Lw.colors.acc.copy(alpha = 0.09f), ButtonShape)
                        .border(1.dp, Lw.colors.acc.copy(alpha = 0.35f), ButtonShape)
                        .padding(start = 14.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("Viewing ${fdate(c.date)}", style = LwType.body, modifier = Modifier.weight(1f))
                    TextButton(onClick = vm::backToLatest, modifier = Modifier.heightIn(min = 48.dp)) { Text("Back to latest") }
                }
            }
        }

        item {
            LevelTrail(t, root, vm::setRoot, Modifier.padding(horizontal = 8.dp))
        }

        item {
            val model = buildWheel(t, c, prev, root)
            LifeWheel(model, Modifier.padding(vertical = 4.dp), animate = animate, onDrill = vm::setRoot)
            Column(Modifier.padding(horizontal = 16.dp)) {
                if (model.zero.isNotEmpty()) {
                    Text(
                        "Left off the wheel at importance 0: " + model.zero.joinToString(", ") { it.name } + ".",
                        style = LwType.small, color = Lw.colors.mut,
                    )
                }
                Legend()
            }
        }

        if (c == null) {
            item {
                Column(Modifier.padding(16.dp)) {
                    Text("Your wheel is drawn after your first check-in.", style = LwType.body, color = Lw.colors.mut)
                    Spacer(Modifier.height(12.dp))
                    Button(
                        onClick = { vm.discardDraft(); vm.showCheckInTab() },
                        shape = ButtonShape,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                    ) { Text("Do your first check-in") }
                }
            }
            return@LazyColumn
        }

        val rows = Scoring.focus(t, c, prev, root)
        val rootArea = root?.let { t.byId[it] }
        item {
            Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 20.dp)) {
                SectionTitle(if (rootArea != null) "Where to focus in ${rootArea.name}" else "Where to focus")
                Spacer(Modifier.height(6.dp))
                Headline(t, rows)
                Spacer(Modifier.height(10.dp))
            }
        }
        val mx = rows.maxOfOrNull { it.priority }?.takeIf { it > 0 } ?: 0.0001
        val shown = if (showAll) rows else rows.take(TOP)
        items(shown, key = { it.areaId }) { r ->
            FocusRowView(
                t, c, r, mx,
                open = r.areaId in openRows,
                onToggle = { openRows = if (r.areaId in openRows) openRows - r.areaId else openRows + r.areaId },
                onDrill = vm::setRoot,
            )
        }
        if (rows.size > TOP) {
            item {
                TextButton(
                    onClick = { showAll = !showAll },
                    contentPadding = PaddingValues(horizontal = 0.dp),
                    modifier = Modifier
                        .padding(horizontal = 16.dp)
                        .heightIn(min = 48.dp)
                        .semantics { stateDescription = if (showAll) "Showing all" else "Showing top 3" },
                ) { Text(if (showAll) "Show top 3 only" else "Show all ${rows.size} areas", style = LwType.body.copy(fontWeight = FontWeight.Medium)) }
            }
        }

        val ins = Scoring.insights(t, c, prev, root)
        if (ins.isNotEmpty()) item { Insights(t, ins, insOpen) { insOpen = !insOpen } }
        item { Spacer(Modifier.height(24.dp)) }
    }
}

@Composable
private fun Header(vm: AppViewModel, c: CheckIn?, prev: CheckIn?, count: Int, lastDate: String?, onData: () -> Unit) {
    val d by vm.data.collectAsStateWithLifecycle()
    val t = d.tree
    val o = Scoring.overall(t, c)
    val po = Scoring.overall(t, prev)
    val change = if (o != null && po != null) Fmt.change(o - po, oneDecimal = true) else null
    val days = lastDate?.let { ChronoUnit.DAYS.between(LocalDate.parse(it), vm.today()) }
    Column(Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ScreenTitle("Life Wheel", Modifier.weight(1f))
            IconButton(onClick = onData, modifier = Modifier.size(48.dp)) {
                Icon(DataIcon, contentDescription = "Data", tint = Lw.colors.ink, modifier = Modifier.size(28.dp))
            }
        }
        Row(Modifier.padding(top = 4.dp, end = 12.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            Column(Modifier.semantics(mergeDescendants = true) {}) {
                Row(verticalAlignment = Alignment.Bottom) {
                    Text(Fmt.one(o), style = LwType.big, color = Lw.colors.ink)
                    if (change != null) {
                        Text(
                            change,
                            style = LwType.bodyBold,
                            color = if (change.startsWith("+")) Lw.colors.up else Lw.colors.acc,
                            modifier = Modifier.padding(start = 6.dp, bottom = 5.dp),
                        )
                    }
                }
                Text("weighted score", style = LwType.small, color = Lw.colors.mut)
            }
            Kpi(count.toString(), if (count == 1) "check-in" else "check-ins")
            Kpi(days?.let { if (it == 1L) "1 day" else "$it days" } ?: "–", "since last check-in")
        }
    }
}

@Composable
private fun Kpi(value: String, label: String) {
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Text(value, style = LwType.section.copy(fontWeight = FontWeight.Bold), color = Lw.colors.ink, modifier = Modifier.padding(top = 8.dp))
        Spacer(Modifier.height(4.dp))
        Text(label, style = LwType.small, color = Lw.colors.mut)
    }
}

/** One-line legend under the wheel. */
@Composable
private fun Legend() {
    val c = Lw.colors
    Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(14.dp, 9.dp).background(c.pet, RoundedCornerShape(2.dp)))
        Text("  Width = importance, fill = score", style = LwType.small, color = c.mut, maxLines = 1)
        Spacer(Modifier.width(14.dp))
        Box(Modifier.width(16.dp).height(1.5.dp).background(c.ink.copy(alpha = 0.45f)))
        Text("  Previous", style = LwType.small, color = c.mut, maxLines = 1)
    }
}

/** Path of names from below [a] down to [leafId], e.g. ["Sleep", "Consistent bedtime"]. */
private fun pathFrom(t: Tree, a: Area, leafId: String): List<String> {
    val out = mutableListOf<String>()
    var x = t.byId[leafId]
    var i = 0
    while (x != null && x.id != a.id && i++ < 40) {
        out.add(0, x.name)
        x = t.parentOf(x)
    }
    return out
}

@Composable
private fun Headline(t: Tree, rows: List<FocusRow>) {
    val hot = rows.filter { it.priority > 0 }
    val text = if (hot.isEmpty()) {
        buildAnnotatedString { append("Everything here is at 10. Enjoy it.") }
    } else {
        val first = t.byId.getValue(hot[0].areaId)
        buildAnnotatedString {
            append("Next: ")
            withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = Lw.colors.acc)) { append(first.name) }
            hot[0].drag?.let { dr -> append(" (mostly " + pathFrom(t, first, dr.leafId).joinToString(" › ").lowercase() + ")") }
            if (hot.size > 1) append(", then " + t.byId.getValue(hot[1].areaId).name)
            append(".")
        }
    }
    Text(text, style = LwType.body.copy(fontSize = LwType.body.fontSize * 1.05f), color = Lw.colors.ink)
}

@Composable
private fun FocusRowView(
    t: Tree,
    c: CheckIn,
    r: FocusRow,
    mx: Double,
    open: Boolean,
    onToggle: () -> Unit,
    onDrill: (String) -> Unit,
) {
    val a = t.byId.getValue(r.areaId)
    val colors = Lw.colors
    val hasKids = t.hasKids(a.id)
    val off = r.importance == 0
    val ch = Fmt.change(r.scoreChange)
    val arrow = if (r.importanceChange > 0) " ↑" else if (r.importanceChange < 0) " ↓" else ""
    val nameColor = if (r.hot) colors.acc else if (hasKids) colors.pet else colors.ink
    Column(
        Modifier
            .fillMaxWidth()
            .alpha(if (off) 0.55f else 1f)
            .padding(horizontal = 16.dp),
    ) {
        HorizontalDivider(color = colors.line)
        // Tapping the row shows the formula and breakdown; the name (when it has sub-areas) drills in.
        Column(
            Modifier
                .fillMaxWidth()
                .clickable(role = Role.Button, onClickLabel = if (open) "Hide details" else "Show details", onClick = onToggle)
                .semantics {
                    contentDescription = "${a.name}: score ${Fmt.area(r.score)}" + (ch?.let { " ($it)" } ?: "") +
                        ", importance ${r.importance}" + (if (r.hot) ", focus" else "")
                    stateDescription = if (open) "Expanded" else "Collapsed"
                },
        ) {
            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) {
                    Text(
                        if (hasKids) "${a.name} ›" else a.name,
                        style = LwType.bodyBold,
                        color = nameColor,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = if (hasKids) {
                            Modifier
                                .heightIn(min = 48.dp)
                                .clickable(role = Role.Button, onClickLabel = "Open ${a.name}") { onDrill(a.id) }
                                .semantics { contentDescription = "${a.name}: open its sub-areas" }
                                .wrapContentHeight(Alignment.CenterVertically)
                        } else {
                            Modifier
                        },
                    )
                }
                Text(
                    buildAnnotatedString {
                        append(Fmt.area(r.score))
                        if (ch != null) withStyle(SpanStyle(color = if (ch.startsWith("+")) colors.up else colors.acc)) { append(" $ch") }
                        append(" · importance ${r.importance}$arrow")
                    },
                    style = LwType.body.copy(fontSize = 14.sp),
                    color = colors.mut,
                    modifier = Modifier.padding(start = 8.dp),
                )
                Icon(
                    if (open) Icons.Filled.KeyboardArrowDown else Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = colors.mut,
                    modifier = Modifier.padding(start = 2.dp).size(20.dp),
                )
            }
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(8.dp)
                    .background(colors.pane, RoundedCornerShape(4.dp)),
            ) {
                Box(
                    Modifier
                        .fillMaxWidth((r.priority / mx).toFloat().coerceIn(0f, 1f))
                        .height(8.dp)
                        .background(if (r.hot) colors.acc else colors.pet, RoundedCornerShape(4.dp)),
                )
            }
            if (open) FocusDetails(t, c, r, a)
            Spacer(Modifier.height(10.dp))
        }
    }
}

@Composable
private fun FocusDetails(t: Tree, c: CheckIn, r: FocusRow, a: Area) {
    val colors = Lw.colors
    Text(
        if (r.importance == 0) "Importance 0: not counted right now"
        else "Importance ${r.importance} × (10 − ${Fmt.area(r.score)}) = ${Fmt.area(r.priority)}",
        style = LwType.small.copy(fontSize = 14.sp), color = colors.mut, modifier = Modifier.padding(top = 6.dp),
    )
    val kids = Scoring.liveKids(t, c, a)
    if (kids.isEmpty()) return
    val path = r.drag?.let { pathFrom(t, a, it.leafId) } ?: emptyList()
    val branch = path.firstOrNull()
    Text(
        buildAnnotatedString {
            kids.forEachIndexed { i, k ->
                if (i > 0) append(" · ")
                val s = "${k.name} ${Fmt.area(Scoring.score(t, c, k))}"
                if (k.name == branch) withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = if (r.hot) colors.acc else colors.ink)) { append(s) } else append(s)
            }
        },
        style = LwType.small.copy(fontSize = 14.sp), color = colors.mut, modifier = Modifier.padding(top = 2.dp),
    )
    if (path.size > 1) {
        Text(
            buildAnnotatedString {
                append("Deepest drag: ")
                withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = colors.ink)) {
                    append(path.joinToString(" › ") + " " + Fmt.area(r.drag?.score))
                }
            },
            style = LwType.small.copy(fontSize = 14.sp), color = colors.mut,
        )
    }
}

/** "N things worth noticing", collapsed to one row that expands in place. */
@Composable
private fun Insights(t: Tree, ins: List<Insight>, open: Boolean, onToggle: () -> Unit) {
    val colors = Lw.colors
    Column(
        Modifier
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .fillMaxWidth()
            .background(colors.pane, CardShape),
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 52.dp)
                .clickable(role = Role.Button, onClick = onToggle)
                .semantics(mergeDescendants = true) { stateDescription = if (open) "Expanded" else "Collapsed" }
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "${ins.size} ${if (ins.size == 1) "thing" else "things"} worth noticing",
                style = LwType.bodyBold,
                color = colors.ink,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            Icon(
                if (open) Icons.Filled.KeyboardArrowUp else Icons.Filled.KeyboardArrowDown,
                contentDescription = null,
                tint = colors.mut,
            )
        }
        if (open) {
            Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for (i in ins) {
                    val name = t.byId[i.areaId]?.name ?: continue
                    Row {
                        Text("•  ", style = LwType.body, color = colors.ink)
                        Text(
                            buildAnnotatedString {
                                withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(name) }
                                when (i) {
                                    is Insight.LowImportanceHighScore ->
                                        append(" scores ${Fmt.area(i.score)} at importance ${i.importance}. Is it taking time from something that matters more?")
                                    is Insight.ImportanceRoseScoreDidNot ->
                                        append(" rose in importance (${i.fromImportance} → ${i.toImportance}) but its score hasn't followed (${Fmt.area(i.fromScore)} → ${Fmt.area(i.toScore)}).")
                                }
                            },
                            style = LwType.body, color = colors.ink,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun EmptyAreas(vm: AppViewModel) {
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle("Set up your areas")
        Text(
            "Pick the areas of your life you want to rate. You can rename, add and remove them any time.",
            style = LwType.body, color = Lw.colors.mut,
        )
        Button(onClick = vm::startWithSuggested, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            Text("Start with suggested areas")
        }
        OutlinedButton(onClick = vm::startFromScratch, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            Text("Start from scratch")
        }
        Text(
            "Suggested: Health & body (Sleep, Movement, Food), Work & career, Money, Partner & love, Family & friends, " +
                "Fun & play, Growth & learning, Home & surroundings.",
            style = LwType.small, color = Lw.colors.mut,
        )
    }
}
