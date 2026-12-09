package com.lifewheel.app.ui.areas

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.Tree
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.ScreenTitle
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType

private data class Row(val area: Area, val depth: Int, val index: Int, val siblings: Int)

private fun flatten(t: Tree): List<Row> {
    val out = mutableListOf<Row>()
    fun walk(list: List<Area>, depth: Int) {
        list.forEachIndexed { i, a ->
            out += Row(a, depth, i, list.size)
            walk(t.kidsOf(a.id), depth + 1)
        }
    }
    walk(t.tops, 0)
    return out
}

@Composable
fun AreasScreen(vm: AppViewModel) {
    val d by vm.data.collectAsStateWithLifecycle()
    val focusId by vm.focusAreaId.collectAsStateWithLifecycle()
    val t = d.tree
    val rows = flatten(t)
    val listState = rememberLazyListState()
    var confirm by remember { mutableStateOf<Area?>(null) }

    LaunchedEffect(focusId, rows.size) {
        val i = rows.indexOfFirst { it.area.id == focusId }
        if (i >= 0) listState.animateScrollToItem(i + 1)
    }

    LazyColumn(Modifier.fillMaxSize(), state = listState) {
        item {
            Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 8.dp)) {
                ScreenTitle("Areas")
                Spacer(Modifier.height(6.dp))
                Text(
                    "Importance is rated at each check-in. Add sub-areas, as deep as you like, to rate an area in more detail; " +
                        "its score becomes their importance-weighted average.",
                    style = LwType.small, color = Lw.colors.mut,
                )
            }
        }
        items(rows, key = { it.area.id }) { r ->
            AreaRow(
                t = t,
                row = r,
                focus = r.area.id == focusId,
                onFocused = vm::focusHandled,
                onRename = { vm.renameArea(r.area.id, it) },
                onAddSub = { vm.addArea(r.area.id) },
                onMove = { up -> vm.moveArea(r.area.id, up) },
                onRemove = { if (t.hasKids(r.area.id)) confirm = r.area else vm.removeArea(r.area.id) },
            )
        }
        item {
            Column(Modifier.padding(16.dp)) {
                if (rows.isEmpty()) {
                    Text("No areas yet.", style = LwType.body, color = Lw.colors.mut)
                    Spacer(Modifier.height(8.dp))
                    TextButton(onClick = vm::startWithSuggested, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text("Start with suggested areas")
                    }
                }
                Button(
                    onClick = { vm.addArea(null) },
                    shape = ButtonShape,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                ) {
                    Icon(Icons.Filled.Add, contentDescription = null)
                    Text("  Add area")
                }
            }
        }
    }

    confirm?.let { a ->
        val n = vm.descendantCount(a.id)
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text("Remove ${a.name}?") },
            text = { Text("Remove ${a.name} and its $n sub-area${if (n == 1) "" else "s"}? Past check-ins keep their history.") },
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
    focus: Boolean,
    onFocused: () -> Unit,
    onRename: (String) -> Unit,
    onAddSub: () -> Unit,
    onMove: (Boolean) -> Unit,
    onRemove: () -> Unit,
) {
    val a = row.area
    val kids = t.kidsOf(a.id)
    val requester = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    var text by remember(a.id, a.name) { mutableStateOf(TextFieldValue(a.name)) }
    var hadFocus by remember { mutableStateOf(false) }

    LaunchedEffect(focus) {
        if (focus) {
            text = text.copy(selection = TextRange(0, text.text.length))
            requester.requestFocus()
            onFocused()
        }
    }

    val colors = Lw.colors
    var focused by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth()) {
        if (row.depth == 0) HorizontalDivider(color = colors.line, modifier = Modifier.padding(horizontal = 16.dp))
        Column(
            Modifier
                .padding(start = (16 + row.depth * 22).dp, end = 4.dp)
                .then(
                    if (row.depth > 0) {
                        Modifier.drawBehind {
                            drawLine(colors.line, Offset(-11.dp.toPx(), 0f), Offset(-11.dp.toPx(), size.height), 1.dp.toPx())
                        }
                    } else Modifier,
                ),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                BasicTextField(
                    value = text,
                    onValueChange = { if (it.text.length <= 60) text = it },
                    singleLine = true,
                    textStyle = (if (row.depth == 0) LwType.bodyBold.copy(fontSize = LwType.body.fontSize * 1.1f) else LwType.body)
                        .copy(color = colors.ink),
                    cursorBrush = SolidColor(colors.pet),
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                    keyboardActions = KeyboardActions(onDone = { focusManager.clearFocus() }),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .focusRequester(requester)
                        .onFocusChanged {
                            if (hadFocus && !it.isFocused) {
                                if (text.text.isBlank()) text = TextFieldValue(a.name) else onRename(text.text)
                            }
                            hadFocus = it.isFocused
                            focused = it.isFocused
                        }
                        .semantics { contentDescription = "Name of ${a.name}, tap to rename" },
                    decorationBox = { inner ->
                        Box(
                            Modifier
                                .heightIn(min = 48.dp)
                                .drawBehind {
                                    val w = if (focused) 2.dp.toPx() else 1.dp.toPx()
                                    drawLine(
                                        if (focused) colors.pet else colors.line,
                                        Offset(0f, size.height - w), Offset(size.width, size.height - w), w,
                                    )
                                },
                            contentAlignment = Alignment.CenterStart,
                        ) { inner() }
                    },
                )
                IconButton(onClick = { onMove(true) }, enabled = row.index > 0, modifier = Modifier.size(48.dp)) {
                    Icon(Icons.Filled.KeyboardArrowUp, contentDescription = "Move ${a.name} up")
                }
                IconButton(onClick = { onMove(false) }, enabled = row.index < row.siblings - 1, modifier = Modifier.size(48.dp)) {
                    Icon(Icons.Filled.KeyboardArrowDown, contentDescription = "Move ${a.name} down")
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(
                    onClick = onAddSub,
                    contentPadding = PaddingValues(horizontal = 0.dp),
                    modifier = Modifier.heightIn(min = 48.dp).semantics { contentDescription = "Add sub-area to ${a.name}" },
                ) { Text("+ Add sub-area", style = LwType.small.copy(fontSize = LwType.small.fontSize * 1.08f)) }
                Spacer(Modifier.size(16.dp))
                TextButton(
                    onClick = onRemove,
                    contentPadding = PaddingValues(horizontal = 0.dp),
                    modifier = Modifier.heightIn(min = 48.dp).semantics { contentDescription = "Remove ${a.name}" },
                ) { Text("Remove", color = colors.acc, style = LwType.small.copy(fontSize = LwType.small.fontSize * 1.08f)) }
                if (kids.isNotEmpty()) {
                    Text(
                        "  ·  average of ${kids.size} sub-area${if (kids.size == 1) "" else "s"}",
                        style = LwType.small, color = colors.mut,
                    )
                }
            }
        }
    }
}
