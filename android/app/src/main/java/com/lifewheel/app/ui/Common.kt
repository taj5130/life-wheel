package com.lifewheel.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.lifewheel.app.scoring.Tree
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

private val dateFmt = DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.US)

/** "Oct 28, 2026" from a calendar date string; never goes through UTC. */
fun fdate(date: String): String = try {
    LocalDate.parse(date.take(10)).format(dateFmt)
} catch (e: Exception) {
    date
}

fun fdate(date: LocalDate): String = date.format(dateFmt)

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, style = LwType.section, color = Lw.colors.ink, modifier = modifier.semantics { heading() })
}

@Composable
fun ScreenTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, style = LwType.title, color = Lw.colors.ink, modifier = modifier.semantics { heading() })
}

/** "All areas › Health & body › Sleep", each part tappable except the current one. */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun LevelTrail(tree: Tree, rootId: String?, onSelect: (String?) -> Unit, modifier: Modifier = Modifier) {
    if (rootId == null) return
    val chain = generateSequence(tree.byId[rootId]) { tree.parentOf(it) }.toList().reversed()
    FlowRow(
        modifier = modifier,
        verticalArrangement = Arrangement.Center,
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        TrailButton("All areas") { onSelect(null) }
        chain.forEachIndexed { i, a ->
            Text("›", color = Lw.colors.mut, modifier = Modifier.padding(horizontal = 2.dp))
            if (i == chain.lastIndex) {
                Text(a.name, style = LwType.bodyBold, color = Lw.colors.ink, modifier = Modifier.padding(horizontal = 8.dp))
            } else {
                TrailButton(a.name) { onSelect(a.id) }
            }
        }
    }
}

@Composable
private fun TrailButton(text: String, onClick: () -> Unit) {
    TextButton(
        onClick = onClick,
        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 0.dp),
        modifier = Modifier.heightIn(min = 48.dp),
    ) { Text(text, style = LwType.body, fontWeight = FontWeight.Medium) }
}
