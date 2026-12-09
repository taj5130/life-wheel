package com.lifewheel.app.ui.account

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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.lifewheel.app.data.AuthState
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.ScreenTitle
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.CardShape
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType

private fun providerName(p: String) = when (p) {
    "google" -> "Google"
    "apple" -> "Apple"
    "email" -> "Email"
    "demo" -> "Demo (data stays on this device)"
    else -> p.replaceFirstChar { it.uppercase() }
}

@Composable
fun AccountScreen(vm: AppViewModel, onBack: () -> Unit) {
    val auth by vm.auth.state.collectAsStateWithLifecycle()
    val user = auth as? AuthState.SignedIn
    var changePw by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(start = 4.dp, top = 4.dp)) {
            IconButton(onClick = onBack, modifier = Modifier.size(48.dp)) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back to wheel")
            }
            ScreenTitle("Account")
        }
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.fillMaxWidth().background(Lw.colors.pane, CardShape).padding(16.dp)) {
                Text("Signed in as", style = LwType.small, color = Lw.colors.mut)
                Text(user?.email?.ifBlank { "–" } ?: "–", style = LwType.bodyBold)
                Spacer(Modifier.height(8.dp))
                Text("Sign-in method", style = LwType.small, color = Lw.colors.mut)
                Text(providerName(user?.provider ?: ""), style = LwType.body)
            }
            if (user?.provider == "email") {
                OutlinedButton(onClick = { changePw = true }, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                    Text("Change password")
                }
            }
            OutlinedButton(onClick = vm::signOut, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text("Sign out")
            }
            Spacer(Modifier.height(12.dp))
            Text("Delete account", style = LwType.section)
            Text(
                "Permanently deletes your account with all your areas and check-ins. This cannot be undone.",
                style = LwType.body, color = Lw.colors.mut,
            )
            OutlinedButton(onClick = { deleting = true }, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text("Delete account", color = Lw.colors.acc)
            }
        }
    }

    if (changePw) {
        var pw by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { changePw = false },
            title = { Text("Change password") },
            text = {
                Column {
                    OutlinedTextField(
                        value = pw, onValueChange = { pw = it }, label = { Text("New password") }, singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    )
                    if (pw.isNotEmpty() && pw.length < 8) Text("At least 8 characters.", style = LwType.small, color = Lw.colors.acc)
                }
            },
            confirmButton = {
                TextButton(enabled = pw.length >= 8, onClick = { changePw = false; vm.changePassword(pw) }) { Text("Save") }
            },
            dismissButton = { TextButton(onClick = { changePw = false }) { Text("Cancel") } },
        )
    }

    if (deleting) {
        var typed by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { deleting = false },
            title = { Text("Delete your account?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("This permanently deletes your account and all your areas and check-ins. Type DELETE to confirm.")
                    OutlinedTextField(value = typed, onValueChange = { typed = it }, singleLine = true, label = { Text("Type DELETE") })
                }
            },
            confirmButton = {
                TextButton(enabled = typed.trim() == "DELETE", onClick = { deleting = false; vm.deleteAccount() }) {
                    Text("Delete forever", color = Lw.colors.acc)
                }
            },
            dismissButton = { TextButton(onClick = { deleting = false }) { Text("Cancel") } },
        )
    }
}
