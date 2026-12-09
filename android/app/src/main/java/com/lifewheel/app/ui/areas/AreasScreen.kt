package com.lifewheel.app.ui.areas

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.Tree
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.ScreenTitle
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.CardShape
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType

/** "⋯" (more, horizontal); not in the core icon set. */
private val MoreHoriz: ImageVector by lazy {
    ImageVector.Builder("MoreHoriz", 24.dp, 24.dp, 24f, 24f).apply {
        path(fill = SolidColor(Color.Black)) {
            for (x in listOf(5f, 12f, 19f)) {
                moveTo(x + 2f, 12f)
                arcTo(2f, 2f, 0f, true, true, x - 2f, 12f)
                arcTo(2f, 2f, 0f, true, true, x + 2f, 12f)
                close()
            }
        }
    }.build()
}

private data class Row(val area: Area, val depth: Int, val index: Int, val siblings: Int)

/** Visible rows: children only under expanded parents. */
private fun flatten(t: Tree, expanded: Set<String>): List<Row> {
    val out = mutableListOf<Row>()
    fun walk(list: List<Area>, depth: Int) {
        list.forEachIndexed { i, a ->
            out += Row(a, depth, i, list.size)
            if (a.id in expanded) walk(t.kidsOf(a.id), depth + 1)
        }
    }
    walk(t.tops, 0)
    return out
}

private fun plural(n: Int, word: String) = if (n == 1) "1 $word" else "$n ${word}s"

@Composable
fun AreasScreen(vm: AppViewModel) {
    val d by vm.data.collectAsStateWithLifecycle()
    val focusId by vm.focusAreaId.collectAsStateWithLifecycle()
    val t = d.tree
    // Collapsed by default.
    var expanded by rememberSaveable { mutableStateOf(setOf<String>()) }
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    val rows = flatten(t, expanded)
    val listState = rememberLazyListState()
    var confirm by remember { mutableStateOf<Area?>(null) }

    // A just-added area: open its ancestors, scroll to it and start renaming it.
    val focusArea = focusId?.let { t.byId[it] }
    LaunchedEffect(focusId, focusArea != null) {
        val a = focusArea ?: return@LaunchedEffect
        val ancestors = generateSequence(t.parentOf(a)) { t.parentOf(it) }.map { it.id }.toSet()
        expanded = expanded + ancestors
        editing = a.id
        vm.focusHandled()
        val i = flatten(t, expanded).indexOfFirst { it.area.id == a.id }
        if (i >= 0) listState.animateScrollToItem(i + 1)
    }

    LazyColumn(Modifier.fillMaxSize(), state = listState) {
        item {
            Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 10.dp)) {
                ScreenTitle("Areas")
                Spacer(Modifier.height(6.dp))
                Text(
                    "Tap a name to rename. Use ⋯ to add sub-areas, move or remove.",
                    style = LwType.small.copy(fontSize = LwType.small.fontSize * 1.08f),
                    color = Lw.colors.mut,
                )
            }
        }
        items(rows, key = { it.area.id }) { r ->
            val id = r.area.id
            AreaRow(
                t = t,
                row = r,
                open = id in expanded,
                editing = editing == id,
                onToggle = { expanded = if (id in expanded) expanded - id else expanded + id },
                onEdit = { editing = id },
                onRename = { name -> editing = null; vm.renameArea(id, name) },
                onAddSub = { expanded = expanded + id; vm.addArea(id) },
                onMove = { up -> vm.moveArea(id, up) },
                onRemove = { if (t.hasKids(id)) confirm = r.area else vm.removeArea(id) },
            )
        }
        item {
            if (rows.isNotEmpty()) HorizontalDivider(color = Lw.colors.line, modifier = Modifier.padding(horizontal = 16.dp))
            Column(Modifier.padding(horizontal = 16.dp, vertical = 16.dp)) {
                if (rows.isEmpty()) {
                    Text("No areas yet. Add one to begin.", style = LwType.body, color = Lw.colors.mut)
                    Spacer(Modifier.height(8.dp))
                    TextButton(onClick = vm::startWithSuggested, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text("Start with suggested areas")
                    }
                }
                Button(
                    onClick = { vm.addArea(null) },
                    shape = ButtonShape,
                    modifier = Modifier.heightIn(min = 48.dp),
                ) {
                    Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(20.dp))
                    Text("  Add area", style = LwType.bodyBold)
                }
            }
        }
    }

    confirm?.let { a ->
        val n = vm.descendantCount(a.id)
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text("Remove ${a.name}?") },
            text = { Text("Remove ${a.name} and its ${plural(n, "sub-area")}? Past check-ins keep their history.") },
            confirmButton = {
                TextButton(onClick = { confirm = null; vm.removeArea(a.id) }) { Text("Remove", color = Lw.colors.acc) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun AreaRow(
    t: Tree,
    row: Row,
    open: Boolean,
    editing: Boolean,
    onToggle: () -> Unit,
    onEdit: () -> Unit,
    onRename: (String) -> Unit,
    onAddSub: () -> Unit,
    onMove: (Boolean) -> Unit,
    onRemove: () -> Unit,
) {
    val a = row.area
    val kids = t.kidsOf(a.id)
    val colors = Lw.colors
    var menu by remember { mutableStateOf(false) }
    val rule = colors.pet.copy(alpha = 0.28f)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp)
            .heightIn(min = 48.dp)
            .drawBehind {
                // Top rule, and one vertical guide per nesting level.
                drawLine(colors.line, Offset(0f, 0f), Offset(size.width, 0f), 1.dp.toPx())
                for (lvl in 0 until row.depth) {
                    val x = (20 + lvl * 20).dp.toPx()
                    drawLine(rule, Offset(x, 0f), Offset(x, size.height), 2.dp.toPx())
                }
            }
            .padding(start = (row.depth * 20).dp),
    ) {
        if (kids.isNotEmpty()) {
            IconButton(
                onClick = onToggle,
                modifier = Modifier
                    .size(40.dp, 48.dp)
                    .semantics {
                        contentDescription = "${a.name}: ${if (open) "hide" else "show"} sub-areas"
                        stateDescription = if (open) "Expanded" else "Collapsed"
                    },
            ) {
                Icon(
                    if (open) Icons.Filled.KeyboardArrowDown else Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = colors.mut,
                )
            }
        } else {
            Spacer(Modifier.size(40.dp, 48.dp))
        }
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            if (editing) {
                RenameField(a, row.depth == 0, onRename)
            } else {
                Text(
                    a.name,
                    style = if (row.depth == 0) LwType.bodyBold.copy(fontSize = LwType.body.fontSize * 1.05f) else LwType.body,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .weight(1f, fill = false)
                        .heightIn(min = 48.dp)
                        .clickable(role = Role.Button, onClickLabel = "Rename", onClick = onEdit)
                        .semantics { contentDescription = "${a.name}, tap to rename" }
                        .padding(start = 4.dp, end = 4.dp, top = 12.dp, bottom = 12.dp),
                )
                if (kids.isNotEmpty()) {
                    Text(
                        plural(kids.size, "sub-area"),
                        style = LwType.small.copy(fontSize = LwType.small.fontSize * 1.08f),
                        color = colors.mut,
                        maxLines = 1,
                        modifier = Modifier.padding(start = 8.dp),
                    )
                }
            }
        }
        Box {
            IconButton(
                onClick = { menu = true },
                colors = IconButtonDefaults.iconButtonColors(containerColor = if (menu) colors.pane else Color.Transparent),
                modifier = Modifier.semantics {
                    contentDescription = "Actions for ${a.name}"
                    stateDescription = if (menu) "Expanded" else "Collapsed"
                },
            ) { Icon(MoreHoriz, contentDescription = null, tint = if (menu) colors.ink else colors.mut) }
            DropdownMenu(
                expanded = menu,
                onDismissRequest = { menu = false },
                shape = CardShape,
                containerColor = colors.bg,
                border = BorderStroke(1.dp, colors.line),
                modifier = Modifier.widthIn(min = 180.dp),
            ) {
                val itemColors = MenuDefaults.itemColors(textColor = colors.ink, disabledTextColor = colors.mut.copy(alpha = 0.6f))
                DropdownMenuItem(text = { Text("Add sub-area", style = LwType.body) }, onClick = { menu = false; onAddSub() }, colors = itemColors)
                DropdownMenuItem(
                    text = { Text("Move up", style = LwType.body) },
                    onClick = { menu = false; onMove(true) },
                    enabled = row.index > 0,
                    colors = itemColors,
                )
                DropdownMenuItem(
                    text = { Text("Move down", style = LwType.body) },
                    onClick = { menu = false; onMove(false) },
                    enabled = row.index < row.siblings - 1,
                    colors = itemColors,
                )
                DropdownMenuItem(
                    text = { Text("Remove", style = LwType.body.copy(fontWeight = FontWeight.Medium)) },
                    onClick = { menu = false; onRemove() },
                    colors = MenuDefaults.itemColors(textColor = colors.acc),
                )
            }
        }
    }
}

/** Inline rename: focused with the name selected; Done or leaving the field saves, a blank name keeps the old one. */
@Composable
private fun RenameField(a: Area, top: Boolean, onDone: (String) -> Unit) {
    val colors = Lw.colors
    val requester = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    var text by remember(a.id) { mutableStateOf(TextFieldValue(a.name, selection = TextRange(0, a.name.length))) }
    var hadFocus by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { requester.requestFocus() }
    BasicTextField(
        value = text,
        onValueChange = { if (it.text.length <= 60) text = it },
        singleLine = true,
        textStyle = (if (top) LwType.bodyBold.copy(fontSize = LwType.body.fontSize * 1.05f) else LwType.body).copy(color = colors.ink),
        cursorBrush = SolidColor(colors.pet),
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { focusManager.clearFocus() }),
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .padding(start = 4.dp, end = 4.dp)
            .focusRequester(requester)
            .onFocusChanged {
                if (hadFocus && !it.isFocused) onDone(text.text.ifBlank { a.name })
                hadFocus = it.isFocused
            }
            .semantics { contentDescription = "Name of ${a.name}" },
        decorationBox = { inner ->
            Box(
                Modifier
                    .heightIn(min = 48.dp)
                    .drawBehind {
                        val w = 2.dp.toPx()
                        drawLine(colors.pet, Offset(0f, size.height - w), Offset(size.width, size.height - w), w)
                    },
                contentAlignment = Alignment.CenterStart,
            ) { inner() }
        },
    )
}
