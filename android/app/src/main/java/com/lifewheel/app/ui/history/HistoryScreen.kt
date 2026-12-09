package com.lifewheel.app.ui.history

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Fmt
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
import com.lifewheel.app.ui.wheel.LifeWheel
import com.lifewheel.app.ui.wheel.buildWheel
import java.time.LocalDate

@Composable
fun HistoryScreen(vm: AppViewModel, onOpen: (String) -> Unit, initialTab: Int = 0) {
    var tab by rememberSaveable { mutableIntStateOf(initialTab) }
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp)) {
            ScreenTitle("History")
            Spacer(Modifier.height(8.dp))
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                listOf("Check-ins", "Trends").forEachIndexed { i, label ->
                    SegmentedButton(
                        selected = tab == i,
                        onClick = { tab = i },
                        shape = SegmentedButtonDefaults.itemShape(i, 2),
                        icon = {},
                        modifier = Modifier.heightIn(min = 48.dp),
                    ) { Text(label) }
                }
            }
        }
        if (tab == 0) CheckInList(vm, onOpen) else Trends(vm)
    }
}

@Composable
private fun CheckInList(vm: AppViewModel, onOpen: (String) -> Unit) {
    val d by vm.data.collectAsStateWithLifecycle()
    val t = d.tree
    if (d.checkIns.isEmpty()) {
        Text(
            "No check-ins yet. Your history appears here after your first check-in.",
            style = LwType.body, color = Lw.colors.mut, modifier = Modifier.padding(16.dp),
        )
        return
    }
    LazyColumn(Modifier.fillMaxSize().padding(top = 8.dp)) {
        items(d.checkIns.asReversed(), key = { it.id }) { c ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button, onClickLabel = "Open check-in") { onOpen(c.id) }
                    .padding(horizontal = 16.dp, vertical = 12.dp)
                    .semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.Top,
            ) {
                Text(
                    Fmt.one(Scoring.overall(t, c)),
                    style = LwType.title,
                    color = Lw.colors.ink,
                    modifier = Modifier.widthIn(min = 64.dp),
                )
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(fdate(c.date), style = LwType.bodyBold)
                    if (c.reflection.isNotBlank()) {
                        Text(
                            c.reflection, style = LwType.body, color = Lw.colors.mut,
                            maxLines = 2, overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
            HorizontalDivider(color = Lw.colors.line, modifier = Modifier.padding(horizontal = 16.dp))
        }
        item { Spacer(Modifier.height(24.dp)) }
    }
}

@Composable
fun HistoryDetailScreen(vm: AppViewModel, id: String, onBack: () -> Unit, animate: Boolean = true) {
    val d by vm.data.collectAsStateWithLifecycle()
    val c = d.checkIn(id)
    var confirmDelete by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(start = 4.dp, top = 4.dp)) {
            IconButton(onClick = onBack, modifier = Modifier.size(48.dp)) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back to history")
            }
            Text(if (c != null) fdate(c.date) else "Check-in", style = LwType.section)
        }
        if (c == null) {
            Text("This check-in was deleted.", style = LwType.body, color = Lw.colors.mut, modifier = Modifier.padding(16.dp))
            return
        }
        val t = d.tree
        val prev = Scoring.previousOf(d.checkIns, c)
        LazyColumn(Modifier.fillMaxSize()) {
            item {
                Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.Bottom) {
                    Text(Fmt.one(Scoring.overall(t, c)), style = LwType.big)
                    Text("  weighted score", style = LwType.small, color = Lw.colors.mut, modifier = Modifier.padding(bottom = 6.dp))
                }
                LifeWheel(buildWheel(t, c, prev, null), animate = animate, maxHeight = 420.dp)
                Spacer(Modifier.height(12.dp))
            }
            item {
                Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { vm.showOnWheel(c.id) }, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                        Text("Show on wheel")
                    }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { vm.editCheckIn(c.id) }, shape = ButtonShape, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
                            Text("Edit")
                        }
                        OutlinedButton(onClick = { confirmDelete = true }, shape = ButtonShape, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
                            Text("Delete", color = Lw.colors.acc)
                        }
                    }
                }
            }
            val notes = t.tops.mapNotNull { a -> c.items[a.id]?.note?.takeIf { it.isNotBlank() }?.let { a to it } }
            if (notes.isNotEmpty()) {
                item {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        SectionTitle("Notes")
                        for ((a, n) in notes) {
                            Column {
                                Text("${a.name} · ${Fmt.area(Scoring.score(t, c, a))}", style = LwType.bodyBold)
                                Text(n, style = LwType.body, color = Lw.colors.ink)
                            }
                        }
                    }
                }
            }
            if (c.reflection.isNotBlank()) {
                item {
                    Column(Modifier.padding(16.dp)) {
                        SectionTitle("Reflection")
                        Spacer(Modifier.height(6.dp))
                        Text(c.reflection, style = LwType.body)
                    }
                }
            }
            item { Spacer(Modifier.height(24.dp)) }
        }
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete this check-in?") },
            text = { Text("The check-in from ${fdate(c?.date ?: "")} will be removed. You can undo right after.") },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; vm.deleteCheckIn(id); onBack() }) { Text("Delete", color = Lw.colors.acc) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Trends(vm: AppViewModel) {
    val d by vm.data.collectAsStateWithLifecycle()
    val root by vm.root.collectAsStateWithLifecycle()
    val t = d.tree
    val scope = Scoring.scopeAreas(t, root)
    val latest = d.latest
    LazyColumn(Modifier.fillMaxSize()) {
        item { LevelTrail(t, root, vm::setRoot, Modifier.padding(horizontal = 8.dp, vertical = 4.dp)) }
        if (latest == null || scope.isEmpty()) {
            item {
                Text("Trends appear after your first check-in.", style = LwType.body, color = Lw.colors.mut, modifier = Modifier.padding(16.dp))
            }
            return@LazyColumn
        }
        item {
            Row(Modifier.padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.width(18.dp).height(2.5.dp).background(Lw.colors.pet))
                Text("  Score (0–10)    ", style = LwType.small, color = Lw.colors.mut)
                DashKey()
                Text("  Importance (0–5, same top)", style = LwType.small, color = Lw.colors.mut)
            }
        }
        items(scope.chunked(2), key = { it.first().id }) { pair ->
            Row(Modifier.padding(horizontal = 12.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                for (a in pair) TrendCard(t, d.checkIns, a, Modifier.weight(1f)) { vm.setRoot(a.id) }
                if (pair.size == 1) Spacer(Modifier.weight(1f))
            }
        }
        item { Spacer(Modifier.height(24.dp)) }
    }
}

@Composable
private fun DashKey() {
    val ink = Lw.colors.ink
    Canvas(Modifier.width(18.dp).height(4.dp)) {
        drawLine(
            ink.copy(alpha = 0.7f), Offset(0f, size.height / 2), Offset(size.width, size.height / 2),
            strokeWidth = 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx())),
        )
    }
}

@Composable
private fun TrendCard(t: Tree, checkIns: List<CheckIn>, a: Area, modifier: Modifier, onDrill: () -> Unit) {
    val colors = Lw.colors
    val latest = checkIns.last()
    val hasKids = t.hasKids(a.id)
    Column(
        modifier
            .background(colors.pane, CardShape)
            .then(if (hasKids) Modifier.clickable(role = Role.Button, onClickLabel = "Open ${a.name}", onClick = onDrill) else Modifier)
            .padding(12.dp),
    ) {
        Text(
            if (hasKids) "${a.name} ›" else a.name,
            style = LwType.bodyBold, color = if (hasKids) colors.pet else colors.ink,
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Text(
            "${Fmt.area(Scoring.score(t, latest, a))} · importance ${Scoring.importance(latest, a)}",
            style = LwType.small, color = colors.mut,
        )
        Spacer(Modifier.height(6.dp))
        TrendChart(t, checkIns, a, Modifier.fillMaxWidth().height(84.dp))
    }
}

@Composable
private fun TrendChart(t: Tree, checkIns: List<CheckIn>, a: Area, modifier: Modifier) {
    val colors = Lw.colors
    val desc = "${a.name} over time: " + checkIns.joinToString("; ") {
        "${fdate(it.date)} score ${Fmt.area(Scoring.score(t, it, a))}, importance ${Scoring.importance(it, a)}"
    }
    Canvas(modifier.semantics { contentDescription = desc }) {
        val days = checkIns.map { LocalDate.parse(it.date).toEpochDay().toFloat() }
        val t0 = days.first()
        val span = days.last() - t0
        val pad = 6.dp.toPx()
        fun x(i: Int) = if (span > 0) pad + (size.width - 2 * pad) * (days[i] - t0) / span else size.width / 2
        fun y(v: Double) = pad + (size.height - 2 * pad) * (1 - (v / 10.0).toFloat())
        for (v in listOf(0.0, 5.0, 10.0)) drawLine(colors.line, Offset(0f, y(v)), Offset(size.width, y(v)), 1.dp.toPx())
        val imp = checkIns.indices.map { Offset(x(it), y(Scoring.importance(checkIns[it], a) * 2.0)) }
        val sc = checkIns.indices.mapNotNull { i -> Scoring.score(t, checkIns[i], a)?.let { Offset(x(i), y(it)) } }
        fun line(pts: List<Offset>, color: androidx.compose.ui.graphics.Color, w: Float, dash: Boolean) {
            if (pts.size < 2) return
            val p = androidx.compose.ui.graphics.Path().apply {
                moveTo(pts[0].x, pts[0].y)
                for (q in pts.drop(1)) lineTo(q.x, q.y)
            }
            drawPath(
                p, color,
                style = Stroke(
                    width = w, cap = StrokeCap.Round, join = StrokeJoin.Round,
                    pathEffect = if (dash) PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())) else null,
                ),
            )
        }
        line(imp, colors.ink.copy(alpha = 0.7f), 1.5.dp.toPx(), true)
        line(sc, colors.pet, 2.5.dp.toPx(), false)
        imp.lastOrNull()?.let { drawCircle(colors.ink, 3.5.dp.toPx(), it) }
        sc.lastOrNull()?.let { drawCircle(colors.pet, 4.dp.toPx(), it) }
    }
}
