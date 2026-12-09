package com.lifewheel.app.ui.data

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.BuildConfig
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.ImportState
import com.lifewheel.app.ui.ScreenTitle
import com.lifewheel.app.ui.SectionTitle
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.CardShape
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Header icon for the Data screen: a stack of three discs (a database). */
val DataIcon: ImageVector by lazy {
    ImageVector.Builder("Data", 24.dp, 24.dp, 24f, 24f).apply {
        val stroke = SolidColor(Color.Black)
        path(stroke = stroke, strokeLineWidth = 2f, strokeLineCap = StrokeCap.Round) {
            // Top ellipse.
            moveTo(4f, 6f)
            arcTo(8f, 3f, 0f, true, true, 20f, 6f)
            arcTo(8f, 3f, 0f, true, true, 4f, 6f)
            // Sides.
            moveTo(4f, 6f); lineTo(4f, 18f)
            moveTo(20f, 6f); lineTo(20f, 18f)
            // Middle and bottom curves.
            moveTo(4f, 12f); arcTo(8f, 3f, 0f, false, false, 20f, 12f)
            moveTo(4f, 18f); arcTo(8f, 3f, 0f, false, false, 20f, 18f)
        }
    }.build()
}

private val exportedAtFmt = DateTimeFormatter.ofPattern("MMM d, yyyy, h:mm a", Locale.US)
private val lastExportFmt = DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.US)

/** An export timestamp in the device's time zone; the raw text if it doesn't parse. */
private fun localTime(iso: String, fmt: DateTimeFormatter): String = try {
    Instant.parse(iso).atZone(ZoneId.systemDefault()).format(fmt)
} catch (e: Exception) {
    iso
}

private fun plural(n: Int, word: String) = if (n == 1) "1 $word" else "$n ${word}s"

/** Spec 2.1: the confirmation shown before an import replaces everything. */
fun importQuestion(s: ImportState.Confirm): String =
    "Replace everything on this device with ${plural(s.areaCount, "area")} and " +
        "${plural(s.checkInCount, "check-in")} from ${localTime(s.data.exportedAt ?: "", exportedAtFmt)}?"

/** Largest file read for import; real exports are far smaller. */
private const val MAX_IMPORT_BYTES = 20 * 1024 * 1024

/** Reads a UTF-8 file; one over [MAX_IMPORT_BYTES] reads as "" (rejected as not an export). */
private fun readLimited(input: InputStream): String {
    val out = ByteArrayOutputStream()
    val buf = ByteArray(64 * 1024)
    while (true) {
        val n = input.read(buf)
        if (n < 0) break
        out.write(buf, 0, n)
        if (out.size() > MAX_IMPORT_BYTES) return ""
    }
    return out.toString(Charsets.UTF_8.name())
}

@Composable
fun DataScreen(vm: AppViewModel, onBack: () -> Unit, startErasing: Boolean = false) {
    val context = LocalContext.current
    val lastExport by vm.lastExportAt.collectAsStateWithLifecycle()
    val importState by vm.importState.collectAsStateWithLifecycle()
    val busy by vm.dataBusy.collectAsStateWithLifecycle()
    var erasing by rememberSaveable { mutableStateOf(startErasing) }

    val exportLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri: Uri? ->
        if (uri != null) vm.export { text ->
            val out = context.contentResolver.openOutputStream(uri, "wt") ?: throw IOException("no output stream")
            out.use { it.write(text.toByteArray(Charsets.UTF_8)) }
        }
    }
    val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) vm.prepareImport {
            val input = context.contentResolver.openInputStream(uri) ?: throw IOException("no input stream")
            input.use { readLimited(it) }
        }
    }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(start = 4.dp, top = 4.dp)) {
            IconButton(onClick = onBack, modifier = Modifier.size(48.dp)) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back to wheel")
            }
            ScreenTitle("Data")
        }
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.fillMaxWidth().background(Lw.colors.pane, CardShape).padding(16.dp)) {
                Text(vm.storageNote, style = LwType.body, color = Lw.colors.ink)
            }

            Spacer(Modifier.height(4.dp))
            SectionTitle("Export and import")
            Text(
                "Export saves all your areas and check-ins to one file you can keep as a backup or open in " +
                    "Life Wheel on another device.",
                style = LwType.body, color = Lw.colors.mut,
            )
            Button(
                onClick = { exportLauncher.launch(vm.exportFileName()) },
                enabled = !busy,
                shape = ButtonShape,
                colors = ButtonDefaults.buttonColors(containerColor = Lw.colors.pet),
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
            ) { Text("Export data") }
            Text(
                lastExport?.let { "Last export: " + localTime(it, lastExportFmt) } ?: "Not exported yet.",
                style = LwType.small, color = Lw.colors.mut,
            )
            OutlinedButton(
                onClick = { importLauncher.launch(arrayOf("application/json", "text/plain", "application/octet-stream")) },
                enabled = !busy,
                shape = ButtonShape,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
            ) { Text("Import data") }
            Text("Importing replaces everything on this phone. You confirm first.", style = LwType.small, color = Lw.colors.mut)

            Spacer(Modifier.height(12.dp))
            SectionTitle("Erase")
            Text("Deletes all areas and check-ins from this phone. Export first to keep a copy.", style = LwType.body, color = Lw.colors.mut)
            if (erasing) {
                EraseConfirm(onCancel = { erasing = false }, onErase = { erasing = false; vm.eraseAll() })
            } else {
                OutlinedButton(
                    onClick = { erasing = true },
                    enabled = !busy,
                    shape = ButtonShape,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                ) { Text("Erase all data", color = Lw.colors.acc) }
            }

            Spacer(Modifier.height(16.dp))
            Text("Life Wheel ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})", style = LwType.small, color = Lw.colors.mut)
        }
    }

    when (val s = importState) {
        is ImportState.Confirm -> AlertDialog(
            onDismissRequest = vm::cancelImport,
            title = { Text("Import data") },
            text = { Text(importQuestion(s)) },
            confirmButton = { TextButton(onClick = vm::confirmImport) { Text("Replace", color = Lw.colors.acc) } },
            dismissButton = { TextButton(onClick = vm::cancelImport) { Text("Cancel") } },
        )
        is ImportState.Rejected -> AlertDialog(
            onDismissRequest = vm::cancelImport,
            title = { Text("Can't import this file") },
            text = { Text(s.message + " Nothing was changed.") },
            confirmButton = { TextButton(onClick = vm::cancelImport) { Text("OK") } },
        )
        ImportState.Idle -> Unit
    }
}

/** Inline confirmation for "Erase all data": the person types ERASE. */
@Composable
private fun EraseConfirm(onCancel: () -> Unit, onErase: () -> Unit) {
    var typed by rememberSaveable { mutableStateOf("") }
    val ok = typed.trim() == "ERASE"
    Column(
        Modifier
            .fillMaxWidth()
            .border(1.dp, Lw.colors.acc.copy(alpha = 0.5f), CardShape)
            .background(Lw.colors.acc.copy(alpha = 0.06f), CardShape)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text("Erase all data?", style = LwType.bodyBold, color = Lw.colors.ink)
        Text(
            "This deletes all areas and check-ins from this phone. It can't be undone. Type ERASE to confirm.",
            style = LwType.body, color = Lw.colors.ink,
        )
        OutlinedTextField(
            value = typed,
            onValueChange = { typed = it.take(20) },
            singleLine = true,
            label = { Text("Type ERASE") },
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
            modifier = Modifier.fillMaxWidth(),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(onClick = onCancel, shape = ButtonShape, modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
                Text("Cancel")
            }
            Button(
                onClick = onErase,
                enabled = ok,
                shape = ButtonShape,
                colors = ButtonDefaults.buttonColors(containerColor = Lw.colors.acc),
                modifier = Modifier.weight(1f).heightIn(min = 48.dp),
            ) { Text("Erase") }
        }
    }
}
