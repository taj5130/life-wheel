package com.lifewheel.app.ui.wheel

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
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
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType
import java.time.LocalDate
import java.time.temporal.ChronoUnit

@Composable
fun WheelScreen(vm: AppViewModel, onAccount: () -> Unit, animate: Boolean = true) {
    val d by vm.data.collectAsStateWithLifecycle()
    val viewingId by vm.viewingId.collectAsStateWithLifecycle()
    val root by vm.root.collectAsStateWithLifecycle()
    val c = d.checkIn(viewingId) ?: d.latest
    val prev = Scoring.previousOf(d.checkIns, c)
    val t = d.tree

    LazyColumn(Modifier.fillMaxSize()) {
        item { Header(vm, c, prev, d.checkIns.size, d.latest?.date, onAccount) }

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
                Spacer(Modifier.height(8.dp))
            }
        }
        val mx = rows.maxOfOrNull { it.priority }?.takeIf { it > 0 } ?: 0.0001
        items(rows, key = { it.areaId }) { r -> FocusRowView(t, c, r, mx, vm::setRoot) }

        val ins = Scoring.insights(t, c, prev, root)
        if (ins.isNotEmpty()) item { Insights(t, ins) }
        item { Spacer(Modifier.height(24.dp)) }
    }
}

@Composable
private fun Header(vm: AppViewModel, c: CheckIn?, prev: CheckIn?, count: Int, lastDate: String?, onAccount: () -> Unit) {
    val d by vm.data.collectAsStateWithLifecycle()
    val t = d.tree
    val o = Scoring.overall(t, c)
    val po = Scoring.overall(t, prev)
    val change = if (o != null && po != null) Fmt.change(o - po, oneDecimal = true) else null
    val days = lastDate?.let { ChronoUnit.DAYS.between(LocalDate.parse(it), vm.today()) }
    Column(Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ScreenTitle("Life Wheel", Modifier.weight(1f))
            IconButton(onClick = onAccount, modifier = Modifier.size(48.dp)) {
                Icon(Icons.Filled.AccountCircle, contentDescription = "Account", tint = Lw.colors.ink, modifier = Modifier.size(30.dp))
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

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Legend() {
    val c = Lw.colors
    FlowRow(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(14.dp, 9.dp).background(c.pet, RoundedCornerShape(2.dp)))
            Text("  Width = importance, fill = score", style = LwType.small, color = c.mut)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(16.dp).height(1.5.dp).background(c.ink.copy(alpha = 0.45f)))
            Text("  Previous check-in", style = LwType.small, color = c.mut)
        }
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

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FocusRowView(t: Tree, c: CheckIn, r: FocusRow, mx: Double, onDrill: (String) -> Unit) {
    val a = t.byId.getValue(r.areaId)
    val colors = Lw.colors
    val hasKids = t.hasKids(a.id)
    val off = r.importance == 0
    Column(
        Modifier
            .fillMaxWidth()
            .alpha(if (off) 0.55f else 1f)
            .padding(horizontal = 16.dp),
    ) {
        HorizontalDivider(color = colors.line)
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .then(if (hasKids) Modifier.clickable(role = Role.Button, onClickLabel = "Open ${a.name}") { onDrill(a.id) } else Modifier),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                if (hasKids) "${a.name} ›" else a.name,
                style = LwType.bodyBold,
                color = if (hasKids) colors.pet else colors.ink,
                modifier = Modifier.weight(1f),
            )
            val ch = Fmt.change(r.scoreChange)
            val arrow = if (r.importanceChange > 0) " ↑" else if (r.importanceChange < 0) " ↓" else ""
            Text(
                buildAnnotatedString {
                    append(Fmt.area(r.score))
                    if (ch != null) withStyle(SpanStyle(color = if (ch.startsWith("+")) colors.up else colors.acc)) { append(" $ch") }
                    append(" · importance ${r.importance}$arrow")
                },
                style = LwType.body.copy(fontSize = LwType.small.fontSize * 1.1f),
                color = colors.mut,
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
        Text(
            if (off) "Importance 0: not counted right now"
            else "Importance ${r.importance} × (10 − ${Fmt.area(r.score)}) = ${Fmt.area(r.priority)}",
            style = LwType.small, color = colors.mut, modifier = Modifier.padding(top = 4.dp),
        )
        val kids = Scoring.liveKids(t, c, a)
        if (kids.isNotEmpty()) {
            val path = r.drag?.let { pathFrom(t, a, it.leafId) } ?: emptyList()
            val branch = path.firstOrNull()
            Text(
                buildAnnotatedString {
                    kids.forEachIndexed { i, k ->
                        if (i > 0) append(" · ")
                        val s = "${k.name} ${Fmt.area(Scoring.score(t, c, k))}"
                        if (k.name == branch) withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = colors.ink)) { append(s) } else append(s)
                    }
                },
                style = LwType.small, color = colors.mut, modifier = Modifier.padding(top = 2.dp),
            )
            if (path.size > 1) {
                Text(
                    buildAnnotatedString {
                        append("Deepest drag: ")
                        withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = colors.ink)) {
                            append(path.joinToString(" › ") + " " + Fmt.area(r.drag?.score))
                        }
                    },
                    style = LwType.small, color = colors.mut,
                )
            }
        }
        Spacer(Modifier.height(10.dp))
    }
}

@Composable
private fun Insights(t: Tree, ins: List<Insight>) {
    val colors = Lw.colors
    Column(
        Modifier
            .padding(16.dp)
            .fillMaxWidth()
            .background(colors.pane, CardShape)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        SectionTitle("Worth noticing")
        for (i in ins) {
            val name = t.byId[i.areaId]?.name ?: continue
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
