package com.lifewheel.app.ui.checkin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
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

private val PillShape = RoundedCornerShape(50)

/** Expanded/collapsed wording for TalkBack. */
internal fun openState(open: Boolean) = if (open) "Expanded" else "Collapsed"

/**
 * Check-in as a stepper (spec 4, Check-in): one top-level area per step, then Review.
 * The draft, including the step, lives in the view model so it survives tab changes.
 */
@Composable
fun CheckInScreen(vm: AppViewModel) {
    val d by vm.data.collectAsStateWithLifecycle()
    val draft by vm.draft.collectAsStateWithLifecycle()
    val saving by vm.saving.collectAsStateWithLifecycle()
    val t = d.tree
    val n = t.tops.size

    if (n == 0) {
        Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            ScreenTitle("New check-in")
            Text("Add some areas first, then come back to rate them.", style = LwType.body, color = Lw.colors.mut)
            Button(onClick = vm::startFromScratch, shape = ButtonShape, modifier = Modifier.heightIn(min = 48.dp)) {
                Text("Go to Areas")
            }
        }
        return
    }

    val dc = vm.draftCheckIn(d, draft)
    val prev = vm.draftPrevious(d, draft)
    val last = n
    val cur = draft.step.coerceIn(0, last)
    val a = if (cur < last) t.tops[cur] else null
    // UI-only state: which row's importance picker is open, which notes were opened.
    var impOpen by rememberSaveable(cur) { mutableStateOf<String?>(null) }
    var noteOpen by rememberSaveable { mutableStateOf(setOf<String>()) }
    var pickDate by remember { mutableStateOf(false) }
    val scroll = rememberScrollState()
    LaunchedEffect(cur) { scroll.scrollTo(0) }

    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(scroll)
                .padding(horizontal = 16.dp),
        ) {
            StepHeader(t, dc, draft, cur, a, onJump = vm::goToStep)
            if (a != null) {
                val rows = RowEnv(t, dc, draft, impOpen, { id -> impOpen = if (impOpen == id) null else id }, vm)
                TopRow(rows, a)
                val kids = t.kidsOf(a.id)
                if (kids.isNotEmpty()) {
                    HorizontalDivider(color = Lw.colors.line, modifier = Modifier.padding(top = 6.dp))
                    kids.forEachIndexed { i, k ->
                        if (i > 0) HorizontalDivider(color = Lw.colors.line)
                        AreaNode(rows, k)
                    }
                }
                NoteField(
                    a = a,
                    value = dc.items[a.id]?.note ?: "",
                    open = a.id in noteOpen || !dc.items[a.id]?.note.isNullOrEmpty(),
                    onOpen = { noteOpen = noteOpen + a.id },
                    onChange = { vm.setNote(a.id, it) },
                )
            } else {
                Review(
                    t = t, dc = dc, prev = prev, draft = draft,
                    onPickDate = { pickDate = true },
                    onReflection = vm::setReflection,
                    onJump = vm::goToStep,
                    onDiscard = vm::discardDraft,
                )
            }
            Spacer(Modifier.height(16.dp))
        }
        StepBar(
            cur = cur,
            review = a == null,
            nextLabel = if (cur == n - 1) "Review" else "Next",
            saving = saving,
            onBack = { vm.goToStep(cur - 1) },
            onNext = { vm.goToStep(cur + 1) },
            onSave = vm::saveDraft,
        )
    }

    if (pickDate) DateDialog(draft.date, vm.today(), onPick = { vm.setDate(it); pickDate = false }, onDismiss = { pickDate = false })
}

@Composable
private fun StepHeader(t: Tree, dc: CheckIn, draft: Draft, cur: Int, a: Area?, onJump: (Int) -> Unit) {
    val colors = Lw.colors
    val n = t.tops.size
    var jumpOpen by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text(
                buildAnnotatedString {
                    append(if (draft.editingId != null) "Edit check-in" else "New check-in")
                    if (draft.dirty) withStyle(SpanStyle(color = colors.acc)) { append(" · Unsaved") }
                },
                style = LwType.small.copy(fontWeight = FontWeight.Medium),
                color = colors.mut,
                modifier = Modifier.weight(1f),
            )
            Box {
                val label = if (a != null) "${cur + 1} of $n" else "Review"
                Button(
                    onClick = { jumpOpen = !jumpOpen },
                    shape = PillShape,
                    colors = ButtonDefaults.buttonColors(
                        containerColor = if (jumpOpen) colors.ink else colors.pane,
                        contentColor = if (jumpOpen) colors.bg else colors.ink,
                    ),
                    contentPadding = PaddingValues(start = 14.dp, end = 8.dp),
                    modifier = Modifier
                        .heightIn(min = 40.dp)
                        .semantics {
                            contentDescription = (if (a != null) "Area ${cur + 1} of $n" else "Review") + ". Jump to another step"
                            stateDescription = openState(jumpOpen)
                        },
                ) {
                    Text(label, style = LwType.bodyBold)
                    Icon(
                        if (jumpOpen) Icons.Filled.KeyboardArrowUp else Icons.Filled.KeyboardArrowDown,
                        contentDescription = null,
                        modifier = Modifier.size(20.dp),
                    )
                }
                DropdownMenu(
                    expanded = jumpOpen,
                    onDismissRequest = { jumpOpen = false },
                    shape = CardShape,
                    containerColor = colors.bg,
                    border = BorderStroke(1.dp, colors.line),
                    modifier = Modifier.widthIn(min = 240.dp),
                ) {
                    t.tops.forEachIndexed { i, top ->
                        JumpItem(
                            name = top.name,
                            score = Fmt.area(Scoring.score(t, dc, top)),
                            current = i == cur,
                            off = Scoring.importance(dc, top) == 0,
                        ) { jumpOpen = false; onJump(i) }
                    }
                    JumpItem("Review and save", null, current = cur == n, off = false) { jumpOpen = false; onJump(n) }
                }
            }
        }
        Row(verticalAlignment = Alignment.Bottom, modifier = Modifier.fillMaxWidth().padding(top = 2.dp)) {
            Text(
                a?.name ?: "Review",
                style = LwType.title.copy(fontSize = 26.sp, lineHeight = 31.sp),
                color = colors.ink,
                modifier = Modifier
                    .weight(1f)
                    .semantics {
                        heading()
                        liveRegion = LiveRegionMode.Polite
                    },
            )
            if (a != null) {
                val s = Fmt.area(Scoring.score(t, dc, a))
                Text(
                    s,
                    style = LwType.big.copy(fontSize = 30.sp, lineHeight = 34.sp),
                    color = colors.ink,
                    modifier = Modifier.padding(start = 12.dp).semantics { contentDescription = "${a.name} score $s" },
                )
            }
        }
        // Thin progress bar: (step + 1) of (areas + review).
        val frac = (cur + 1f) / (n + 1f)
        Box(
            Modifier
                .padding(top = 10.dp)
                .fillMaxWidth()
                .height(4.dp)
                .background(colors.pane, RoundedCornerShape(2.dp)),
        ) {
            Box(Modifier.fillMaxWidth(frac).height(4.dp).background(colors.pet, RoundedCornerShape(2.dp)))
        }
    }
}

@Composable
private fun JumpItem(name: String, score: String?, current: Boolean, off: Boolean, onClick: () -> Unit) {
    val colors = Lw.colors
    DropdownMenuItem(
        text = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    name,
                    style = if (current) LwType.bodyBold else LwType.body,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (score != null) {
                    Text(score, style = LwType.bodyBold, modifier = Modifier.padding(start = 16.dp))
                }
            }
        },
        onClick = onClick,
        colors = androidx.compose.material3.MenuDefaults.itemColors(
            textColor = if (current) colors.pet else colors.ink,
        ),
        modifier = Modifier
            .padding(horizontal = 6.dp)
            .background(if (current) colors.pet.copy(alpha = 0.10f) else Color.Transparent, ButtonShape)
            .alpha(if (off) 0.55f else 1f)
            .semantics { selected = current },
    )
}

/** What every row needs; keeps the recursive composables' parameter lists short. */
private class RowEnv(
    val t: Tree,
    val dc: CheckIn,
    val draft: Draft,
    val impOpen: String?,
    val toggleImp: (String) -> Unit,
    val vm: AppViewModel,
)

/** "Importance 4" chip; tapping it shows the 0–5 picker for this row only. */
@Composable
private fun ImpChip(a: Area, value: Int, open: Boolean, onToggle: () -> Unit) {
    val colors = Lw.colors
    AssistChip(
        onClick = onToggle,
        label = {
            Text(
                "Importance $value",
                style = LwType.small.copy(fontSize = 14.sp, textDecoration = if (value == 0) TextDecoration.LineThrough else null),
            )
        },
        shape = PillShape,
        colors = AssistChipDefaults.assistChipColors(
            containerColor = if (open) colors.ink else colors.pane,
            labelColor = if (open) colors.bg else colors.mut,
        ),
        border = null,
        modifier = Modifier.semantics {
            contentDescription = "Importance of ${a.name}: $value" + if (value == 0) ", not counted" else ""
            stateDescription = openState(open)
        },
    )
}

@Composable
private fun ImpPicker(a: Area, value: Int, onPick: (Int) -> Unit) {
    val colors = Lw.colors
    Column(Modifier.fillMaxWidth().padding(top = 2.dp, bottom = 4.dp)) {
        SingleChoiceSegmentedButtonRow(
            Modifier
                .fillMaxWidth()
                .semantics { contentDescription = "Importance of ${a.name}" },
        ) {
            for (i in 0..5) {
                SegmentedButton(
                    selected = value == i,
                    onClick = { onPick(i) },
                    shape = SegmentedButtonDefaults.itemShape(index = i, count = 6),
                    icon = {},
                    colors = SegmentedButtonDefaults.colors(
                        activeContainerColor = colors.ink,
                        activeContentColor = colors.bg,
                        activeBorderColor = colors.ink,
                        inactiveContainerColor = colors.bg,
                        inactiveContentColor = colors.ink,
                        inactiveBorderColor = colors.line,
                    ),
                    modifier = Modifier
                        .heightIn(min = 48.dp)
                        .semantics { contentDescription = "Importance $i for ${a.name}" },
                ) { Text("$i", style = LwType.bodyBold) }
            }
        }
        Text("0 = not counted for now", style = LwType.small, color = colors.mut, modifier = Modifier.padding(top = 4.dp))
    }
}

@Composable
private fun ScoreSlider(a: Area, value: Int, onChange: (Int) -> Unit) {
    val colors = Lw.colors
    Slider(
        value = value.toFloat(),
        onValueChange = { onChange(Math.round(it)) },
        valueRange = 0f..10f,
        steps = 9,
        colors = SliderDefaults.colors(
            thumbColor = colors.pet,
            activeTrackColor = colors.pet,
            inactiveTrackColor = colors.line,
            activeTickColor = colors.bg.copy(alpha = 0.6f),
            inactiveTickColor = colors.mut.copy(alpha = 0.5f),
        ),
        modifier = Modifier
            .fillMaxWidth()
            .height(40.dp)
            .semantics {
                contentDescription = "Score for ${a.name}, 0 to 10"
                stateDescription = "$value out of 10"
            },
    )
}

private fun leafValue(dc: CheckIn, a: Area): Int = Math.round(dc.items[a.id]?.score ?: 5.0).toInt()

/** The step's own area: its importance chip, and its slider when it has no sub-areas. */
@Composable
private fun TopRow(env: RowEnv, a: Area) {
    val imp = env.dc.items[a.id]?.importance ?: a.defaultImportance
    val leaf = !env.t.hasKids(a.id)
    Column(Modifier.fillMaxWidth().alpha(if (imp == 0) 0.55f else 1f)) {
        ImpChip(a, imp, env.impOpen == a.id) { env.toggleImp(a.id) }
        if (env.impOpen == a.id) ImpPicker(a, imp) { env.vm.setImportance(a.id, it); env.toggleImp(a.id) }
        if (leaf) ScoreSlider(a, leafValue(env.dc, a)) { env.vm.setScore(a.id, it) }
    }
}

/** A sub-area: a compact row with a slider, or a group header with its children indented. */
@Composable
private fun AreaNode(env: RowEnv, a: Area) {
    val colors = Lw.colors
    val kids = env.t.kidsOf(a.id)
    val imp = env.dc.items[a.id]?.importance ?: a.defaultImportance
    val open = env.impOpen == a.id
    val off = imp == 0
    if (kids.isEmpty()) {
        val v = leafValue(env.dc, a)
        Column(Modifier.fillMaxWidth().alpha(if (off) 0.55f else 1f).padding(top = 4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    a.name,
                    style = LwType.body.copy(fontWeight = FontWeight.Medium),
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f).padding(end = 8.dp),
                )
                ImpChip(a, imp, open) { env.toggleImp(a.id) }
                Text(
                    "$v",
                    style = LwType.section.copy(fontWeight = FontWeight.Bold),
                    color = colors.ink,
                    modifier = Modifier.widthIn(min = 32.dp).padding(start = 8.dp).semantics { contentDescription = "Score $v" },
                    textAlign = androidx.compose.ui.text.style.TextAlign.End,
                )
            }
            if (open) ImpPicker(a, imp) { env.vm.setImportance(a.id, it); env.toggleImp(a.id) }
            ScoreSlider(a, v) { env.vm.setScore(a.id, it) }
        }
        return
    }
    val expanded = a.id !in env.draft.collapsed
    val s = Fmt.area(Scoring.score(env.t, env.dc, a))
    Column(Modifier.fillMaxWidth().alpha(if (off) 0.55f else 1f)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.heightIn(min = 48.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = 48.dp)
                    .clickable(role = Role.Button, onClickLabel = if (expanded) "Collapse" else "Expand") { env.vm.toggleCollapsed(a.id) }
                    .semantics(mergeDescendants = true) { stateDescription = openState(expanded) },
            ) {
                Icon(
                    if (expanded) Icons.Filled.KeyboardArrowDown else Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = colors.mut,
                    modifier = Modifier.size(22.dp),
                )
                Text(
                    a.name,
                    style = LwType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 15.sp),
                    color = colors.mut,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(start = 4.dp, end = 8.dp),
                )
            }
            ImpChip(a, imp, open) { env.toggleImp(a.id) }
            Text(
                s,
                style = LwType.bodyBold.copy(fontSize = 17.sp),
                color = colors.mut,
                modifier = Modifier.widthIn(min = 32.dp).padding(start = 8.dp).semantics { contentDescription = "${a.name} score $s" },
                textAlign = androidx.compose.ui.text.style.TextAlign.End,
            )
        }
        if (open) ImpPicker(a, imp) { env.vm.setImportance(a.id, it); env.toggleImp(a.id) }
        if (expanded) {
            val rule = colors.pet.copy(alpha = 0.28f)
            Column(
                Modifier
                    .padding(start = 2.dp, bottom = 4.dp)
                    .drawBehind { drawLine(rule, Offset(0f, 0f), Offset(0f, size.height), strokeWidth = 2.dp.toPx()) }
                    .padding(start = 12.dp),
            ) {
                kids.forEachIndexed { i, k ->
                    if (i > 0) HorizontalDivider(color = colors.line)
                    AreaNode(env, k)
                }
            }
        }
    }
}

@Composable
private fun NoteField(a: Area, value: String, open: Boolean, onOpen: () -> Unit, onChange: (String) -> Unit) {
    val focus = remember { FocusRequester() }
    var justOpened by remember { mutableStateOf(false) }
    if (!open) {
        TextButton(
            onClick = { justOpened = true; onOpen() },
            contentPadding = PaddingValues(horizontal = 0.dp),
            modifier = Modifier.padding(top = 4.dp).heightIn(min = 48.dp).semantics { stateDescription = openState(false) },
        ) { Text("+ Add note", style = LwType.body.copy(fontWeight = FontWeight.Medium)) }
        return
    }
    LaunchedEffect(Unit) {
        if (justOpened) focus.requestFocus()
        justOpened = false
    }
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        label = { Text("Note on ${a.name}") },
        modifier = Modifier.fillMaxWidth().padding(top = 10.dp).focusRequester(focus),
        minLines = 2,
        maxLines = 4,
        shape = ButtonShape,
    )
}

/** An area whose score or importance differs from the previous check-in. */
internal data class Change(
    val area: Area,
    val top: Area,
    val from: Double?,
    val to: Double?,
    val impFrom: Int,
    val impTo: Int,
)

private fun r1(v: Double) = Math.round(v * 10) / 10.0

/** Areas (any depth, tree order) whose shown score or importance changed between [prev] and [dc]. */
internal fun changes(t: Tree, dc: CheckIn, prev: CheckIn?): List<Change> {
    if (prev == null) return emptyList()
    val out = mutableListOf<Change>()
    fun walk(a: Area, top: Area) {
        val s = Scoring.score(t, dc, a)
        val ps = Scoring.score(t, prev, a)
        val w = Scoring.importance(dc, a)
        val pw = Scoring.importance(prev, a)
        val sc = s != null && ps != null && r1(s) != r1(ps)
        if (sc || w != pw) out += Change(a, top, ps, s, pw, w)
        for (k in t.kidsOf(a.id)) walk(k, top)
    }
    for (top in t.tops) walk(top, top)
    return out
}

@Composable
private fun Review(
    t: Tree,
    dc: CheckIn,
    prev: CheckIn?,
    draft: Draft,
    onPickDate: () -> Unit,
    onReflection: (String) -> Unit,
    onJump: (Int) -> Unit,
    onDiscard: () -> Unit,
) {
    val colors = Lw.colors
    Column(Modifier.fillMaxWidth().padding(top = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Date", style = LwType.bodyBold, modifier = Modifier.width(56.dp))
            OutlinedButton(
                onClick = onPickDate,
                shape = ButtonShape,
                modifier = Modifier.heightIn(min = 48.dp).semantics { contentDescription = "Check-in date, ${fdate(draft.date)}. Change date" },
            ) {
                Icon(Icons.Filled.DateRange, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(fdate(draft.date))
            }
        }
        val o = Scoring.overall(t, dc)
        val po = Scoring.overall(t, prev)
        val ch = if (o != null && po != null) Fmt.change(o - po, oneDecimal = true) else null
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .padding(top = 12.dp)
                .fillMaxWidth()
                .background(colors.pane, CardShape)
                .padding(horizontal = 14.dp, vertical = 10.dp)
                .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        ) {
            Text("Overall", style = LwType.bodyBold)
            Text(Fmt.one(o), style = LwType.big.copy(fontSize = 26.sp, lineHeight = 30.sp), modifier = Modifier.padding(start = 8.dp))
            if (ch != null) {
                Text(
                    ch,
                    style = LwType.bodyBold,
                    color = if (ch.startsWith("+")) colors.up else colors.acc,
                    modifier = Modifier.padding(start = 8.dp),
                )
            }
            Text(
                if (prev != null) "vs ${Fmt.one(po)} on ${fdate(prev.date)}" else "first check-in",
                style = LwType.small.copy(fontSize = 14.sp),
                color = colors.mut,
                modifier = Modifier.padding(start = 8.dp).weight(1f),
            )
        }
        if (prev != null) {
            val list = changes(t, dc, prev)
            Text(
                if (list.isNotEmpty()) "Changed since ${fdate(prev.date)}" else "No changes since ${fdate(prev.date)}",
                style = LwType.bodyBold.copy(fontSize = 15.sp),
                modifier = Modifier.padding(top = 16.dp, bottom = 2.dp).semantics { heading() },
            )
            list.forEachIndexed { i, x ->
                if (i > 0) HorizontalDivider(color = colors.line)
                ChangeRow(x) { onJump(t.tops.indexOf(x.top)) }
            }
        }
        Text("Reflection", style = LwType.bodyBold, modifier = Modifier.padding(top = 16.dp, bottom = 6.dp))
        OutlinedTextField(
            value = dc.reflection,
            onValueChange = onReflection,
            placeholder = {
                Text("What changed since last time? What one thing will you do before the next check-in?", style = LwType.body)
            },
            modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Reflection" },
            minLines = 3,
            shape = ButtonShape,
        )
        if (draft.dirty || draft.editingId != null) {
            TextButton(
                onClick = onDiscard,
                contentPadding = PaddingValues(horizontal = 0.dp),
                modifier = Modifier.padding(top = 4.dp).heightIn(min = 48.dp),
            ) { Text("Discard changes", color = colors.acc) }
        }
    }
}

@Composable
private fun ChangeRow(x: Change, onClick: () -> Unit) {
    val colors = Lw.colors
    val ds = if (x.from != null && x.to != null) Fmt.change(x.to - x.from) else null
    val dw = x.impTo - x.impFrom
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .clickable(role = Role.Button, onClickLabel = "Edit") { onClick() }
            .padding(vertical = 4.dp)
            .semantics(mergeDescendants = true) {},
    ) {
        Text(
            buildAnnotatedString {
                append(x.area.name)
                if (x.top.id != x.area.id) {
                    withStyle(SpanStyle(color = colors.mut, fontSize = 13.sp)) { append(" · ${x.top.name}") }
                }
            },
            style = LwType.body,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f).padding(end = 8.dp),
        )
        Column(horizontalAlignment = Alignment.End) {
            if (ds != null) {
                Text(
                    buildAnnotatedString {
                        append("${Fmt.area(x.from)} → ${Fmt.area(x.to)} ")
                        withStyle(SpanStyle(fontWeight = FontWeight.SemiBold, color = if (ds.startsWith("+")) colors.up else colors.acc)) { append(ds) }
                    },
                    style = LwType.small.copy(fontSize = 14.sp),
                    color = colors.mut,
                )
            }
            if (dw != 0) {
                Text("importance ${x.impFrom} → ${x.impTo}", style = LwType.small.copy(fontSize = 14.sp), color = colors.mut)
            }
        }
    }
}

/** Back / Next (or Save on Review), pinned above the tab bar. */
@Composable
private fun StepBar(
    cur: Int,
    review: Boolean,
    nextLabel: String,
    saving: Boolean,
    onBack: () -> Unit,
    onNext: () -> Unit,
    onSave: () -> Unit,
) {
    Column(Modifier.fillMaxWidth().background(Lw.colors.bg)) {
        HorizontalDivider(color = Lw.colors.line)
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedButton(
                onClick = onBack,
                enabled = cur > 0,
                shape = ButtonShape,
                modifier = Modifier.weight(1f).heightIn(min = 48.dp),
            ) { Text("Back", style = LwType.bodyBold) }
            if (review) {
                Button(
                    onClick = onSave,
                    enabled = !saving,
                    shape = ButtonShape,
                    modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                ) { Text(if (saving) "Saving…" else "Save check-in", style = LwType.bodyBold) }
            } else {
                Button(
                    onClick = onNext,
                    shape = ButtonShape,
                    modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                ) { Text(nextLabel, style = LwType.bodyBold) }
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
