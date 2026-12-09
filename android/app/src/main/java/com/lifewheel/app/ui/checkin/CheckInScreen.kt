package com.lifewheel.app.ui.checkin

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Button
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Fmt
import com.lifewheel.app.scoring.Scoring
import com.lifewheel.app.scoring.Tree
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.Draft
import com.lifewheel.app.ui.ScreenTitle
import com.lifewheel.app.ui.fdate
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.CardShape
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

@Composable
fun CheckInScreen(vm: AppViewModel) {
    val d by vm.data.collectAsStateWithLifecycle()
    val draft by vm.draft.collectAsStateWithLifecycle()
    val saving by vm.saving.collectAsStateWithLifecycle()
    val t = d.tree
    val dc = vm.draftCheckIn(d, draft)
    val prev = vm.draftPrevious(d, draft)
    var pickDate by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxSize()) {
        Summary(t, dc, prev)
        LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item {
                Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp)) {
                    ScreenTitle(if (draft.editingId != null) "Edit check-in" else "New check-in")
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("Date", style = LwType.bodyBold, modifier = Modifier.width(56.dp))
                        OutlinedButton(
                            onClick = { pickDate = true },
                            shape = ButtonShape,
                            modifier = Modifier.heightIn(min = 48.dp).semantics { contentDescription = "Check-in date, ${fdate(draft.date)}. Change date" },
                        ) {
                            Icon(Icons.Filled.DateRange, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(fdate(draft.date))
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    Text(
                        "For each area: how it is going (0–10) and how much it matters right now (0–5; 0 means it doesn't count for now).",
                        style = LwType.small, color = Lw.colors.mut,
                    )
                }
            }
            if (t.tops.isEmpty()) {
                item {
                    Text(
                        "Add areas on the Areas tab first.",
                        style = LwType.body, color = Lw.colors.mut, modifier = Modifier.padding(16.dp),
                    )
                }
            }
            items(t.tops, key = { it.id }) { a ->
                Column(
                    Modifier
                        .padding(horizontal = 12.dp)
                        .fillMaxWidth()
                        .background(Lw.colors.pane, CardShape)
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                ) {
                    AreaEditor(vm, t, dc, draft, a, depth = 0)
                    OutlinedTextField(
                        value = dc.items[a.id]?.note ?: "",
                        onValueChange = { vm.setNote(a.id, it) },
                        placeholder = { Text("Note on ${a.name} (optional)", style = LwType.body) },
                        modifier = Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 4.dp)
                            .semantics { contentDescription = "Note on ${a.name}" },
                        singleLine = false,
                        maxLines = 4,
                        shape = ButtonShape,
                    )
                }
            }
            item {
                Column(Modifier.padding(horizontal = 16.dp)) {
                    Text("Reflection", style = LwType.bodyBold)
                    Spacer(Modifier.height(6.dp))
                    OutlinedTextField(
                        value = dc.reflection,
                        onValueChange = vm::setReflection,
                        placeholder = {
                            Text("What changed since last time? What one thing will you do before the next check-in?", style = LwType.body)
                        },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 120.dp).semantics { contentDescription = "Reflection" },
                        shape = ButtonShape,
                    )
                    Spacer(Modifier.height(16.dp))
                    Button(
                        onClick = vm::saveDraft,
                        enabled = !saving && t.tops.isNotEmpty(),
                        shape = ButtonShape,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp),
                    ) { Text(if (saving) "Saving…" else "Save check-in", style = LwType.bodyBold) }
                    if (draft.dirty || draft.editingId != null) {
                        TextButton(
                            onClick = vm::discardDraft,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                        ) { Text("Discard changes") }
                    }
                    Spacer(Modifier.height(24.dp))
                }
            }
        }
    }

    if (pickDate) DateDialog(draft.date, vm.today(), onPick = { vm.setDate(it); pickDate = false }, onDismiss = { pickDate = false })
}

@Composable
private fun Summary(t: Tree, dc: CheckIn, prev: CheckIn?) {
    val o = Scoring.overall(t, dc)
    val po = Scoring.overall(t, prev)
    val ch = if (o != null && po != null) Fmt.change(o - po, oneDecimal = true) else null
    Column(Modifier.background(Lw.colors.bg)) {
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp)
                .semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("Draft score ", style = LwType.body, color = Lw.colors.mut)
            Text(Fmt.one(o), style = LwType.section.copy(fontWeight = FontWeight.Bold))
            if (ch != null) {
                Text(
                    " $ch",
                    style = LwType.bodyBold,
                    color = if (ch.startsWith("+")) Lw.colors.up else Lw.colors.acc,
                )
            }
            Spacer(Modifier.weight(1f))
            if (prev != null) Text("vs ${fdate(prev.date)}", style = LwType.small, color = Lw.colors.mut)
        }
        HorizontalDivider(color = Lw.colors.line)
    }
}

@Composable
private fun AreaEditor(vm: AppViewModel, t: Tree, dc: CheckIn, draft: Draft, a: Area, depth: Int) {
    val kids = t.kidsOf(a.id)
    val leaf = kids.isEmpty()
    val expanded = a.id !in draft.collapsed
    val imp = dc.items[a.id]?.importance ?: a.defaultImportance
    val score = Scoring.score(t, dc, a)
    Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.heightIn(min = 48.dp)) {
            if (!leaf) {
                IconButton(onClick = { vm.toggleCollapsed(a.id) }, modifier = Modifier.size(40.dp)) {
                    Icon(
                        if (expanded) Icons.Filled.KeyboardArrowDown else Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = if (expanded) "Collapse ${a.name}" else "Expand ${a.name}",
                    )
                }
            }
            Text(
                a.name,
                style = if (depth == 0) LwType.bodyBold.copy(fontSize = LwType.body.fontSize * 1.05f) else LwType.bodyBold,
                modifier = Modifier.weight(1f),
            )
            Text(
                Fmt.area(score),
                style = LwType.section.copy(fontWeight = FontWeight.Bold),
                color = if (leaf) Lw.colors.ink else Lw.colors.mut,
                modifier = Modifier.semantics { contentDescription = (if (leaf) "Score " else "Computed score ") + Fmt.area(score) },
            )
        }
        if (leaf) {
            val v = (dc.items[a.id]?.score ?: 5.0).toFloat()
            Slider(
                value = v,
                onValueChange = { vm.setScore(a.id, Math.round(it)) },
                valueRange = 0f..10f,
                steps = 9,
                colors = SliderDefaults.colors(
                    thumbColor = Lw.colors.pet,
                    activeTrackColor = Lw.colors.pet,
                    inactiveTrackColor = Lw.colors.line,
                    activeTickColor = Lw.colors.bg.copy(alpha = 0.6f),
                    inactiveTickColor = Lw.colors.mut.copy(alpha = 0.5f),
                ),
                modifier = Modifier.fillMaxWidth().semantics {
                    contentDescription = "Score for ${a.name}, 0 to 10"
                    stateDescription = "${Math.round(v)}"
                },
            )
        }
        ImportancePicker(a.name, imp) { vm.setImportance(a.id, it) }
        if (!leaf && expanded) {
            val rule = Lw.colors.line
            Column(
                Modifier
                    .padding(start = 14.dp, top = 4.dp)
                    .drawBehind { drawLine(rule, Offset(0f, 0f), Offset(0f, size.height), strokeWidth = 1.dp.toPx()) }
                    .padding(start = 12.dp),
            ) {
                for (k in kids) AreaEditor(vm, t, dc, draft, k, depth + 1)
            }
        }
    }
}

@Composable
private fun ImportancePicker(name: String, value: Int, onChange: (Int) -> Unit) {
    Column(Modifier.fillMaxWidth()) {
        Text("Importance", style = LwType.small, color = Lw.colors.mut, modifier = Modifier.padding(bottom = 2.dp))
        SingleChoiceSegmentedButtonRow(
            Modifier
                .fillMaxWidth()
                .semantics { contentDescription = "Importance of $name" },
        ) {
            for (i in 0..5) {
                SegmentedButton(
                    selected = value == i,
                    onClick = { onChange(i) },
                    shape = SegmentedButtonDefaults.itemShape(index = i, count = 6),
                    icon = {},
                    colors = SegmentedButtonDefaults.colors(
                        activeContainerColor = Lw.colors.pet,
                        activeContentColor = Lw.colors.bg,
                        activeBorderColor = Lw.colors.pet,
                        inactiveContainerColor = Lw.colors.bg,
                        inactiveContentColor = Lw.colors.ink,
                        inactiveBorderColor = Lw.colors.line,
                    ),
                    modifier = Modifier
                        .heightIn(min = 48.dp)
                        .semantics { contentDescription = "Importance $i for $name" },
                ) { Text("$i", style = LwType.bodyBold) }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DateDialog(current: LocalDate, today: LocalDate, onPick: (LocalDate) -> Unit, onDismiss: () -> Unit) {
    // DatePicker works in UTC milliseconds; convert at UTC midnight so the calendar date never shifts.
    val state = rememberDatePickerState(
        initialSelectedDateMillis = current.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
    )
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                val ms = state.selectedDateMillis
                if (ms != null) onPick(Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate()) else onDismiss()
            }) { Text("OK") }
        },
        dismissButton = {
            TextButton(onClick = { onPick(today) }) { Text("Today") }
        },
    ) { DatePicker(state = state) }
}
