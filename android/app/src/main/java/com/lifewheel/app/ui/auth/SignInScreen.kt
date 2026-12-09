package com.lifewheel.app.ui.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.lifewheel.app.data.AuthGateway
import com.lifewheel.app.data.FriendlyException
import com.lifewheel.app.data.SignUpResult
import com.lifewheel.app.ui.theme.ButtonShape
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.theme.LwType
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class SignInStep { Start, Code, Password, CheckEmail }

data class SignInUi(
    val step: SignInStep = SignInStep.Start,
    val email: String = "",
    val password: String = "",
    val code: String = "",
    val busy: Boolean = false,
    val error: String? = null,
    val info: String? = null,
    /** Epoch millis when "Resend code" becomes available again. */
    val resendAt: Long = 0L,
)

class SignInViewModel(private val auth: AuthGateway, private val now: () -> Long = System::currentTimeMillis) : ViewModel() {
    private val _ui = MutableStateFlow(SignInUi())
    val ui: StateFlow<SignInUi> = _ui.asStateFlow()

    fun setEmail(v: String) = _ui.update { it.copy(email = v.trim(), error = null) }
    fun setPassword(v: String) = _ui.update { it.copy(password = v, error = null) }
    fun setCode(v: String) = _ui.update { it.copy(code = v.filter(Char::isDigit).take(6), error = null) }
    fun usePassword() = _ui.update { if (emailOk(it)) it.copy(step = SignInStep.Password, error = null, info = null) else it.copy(error = EMAIL_ERROR) }
    fun differentEmail() = _ui.update { SignInUi(email = "") }
    fun back() = _ui.update { it.copy(step = SignInStep.Start, error = null, info = null, password = "", code = "") }

    private fun emailOk(s: SignInUi) = EMAIL.matches(s.email)

    private fun run(block: suspend () -> Unit) {
        if (_ui.value.busy) return
        viewModelScope.launch {
            _ui.update { it.copy(busy = true, error = null) }
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: FriendlyException) {
                _ui.update { it.copy(error = e.message) }
            } catch (e: Exception) {
                _ui.update { it.copy(error = e.message ?: "Something went wrong. Try again.") }
            } finally {
                _ui.update { it.copy(busy = false) }
            }
        }
    }

    fun sendCode() {
        if (!emailOk(_ui.value)) {
            _ui.update { it.copy(error = EMAIL_ERROR) }
            return
        }
        run {
            auth.sendEmailCode(_ui.value.email)
            _ui.update { it.copy(step = SignInStep.Code, code = "", resendAt = now() + 60_000, info = "We sent a 6-digit code to ${it.email}.") }
        }
    }

    fun verify() {
        if (_ui.value.code.length != 6) {
            _ui.update { it.copy(error = "Enter the 6-digit code from the email.") }
            return
        }
        run {
            try {
                auth.verifyEmailCode(_ui.value.email, _ui.value.code)
            } catch (e: FriendlyException) {
                throw e
            } catch (e: Exception) {
                throw FriendlyException("That code is wrong or has expired.", e)
            }
        }
    }

    fun signIn() {
        if (_ui.value.password.isEmpty()) {
            _ui.update { it.copy(error = "Enter your password.") }
            return
        }
        run { auth.signInWithPassword(_ui.value.email, _ui.value.password) }
    }

    fun createAccount() {
        if (_ui.value.password.length < 8) {
            _ui.update { it.copy(error = "Choose a password of at least 8 characters.") }
            return
        }
        run {
            when (auth.signUp(_ui.value.email, _ui.value.password)) {
                SignUpResult.CheckEmail -> _ui.update {
                    it.copy(step = SignInStep.CheckEmail, info = "Check your email to confirm your account, then sign in.")
                }
                SignUpResult.SignedIn -> Unit
            }
        }
    }

    fun forgotPassword() {
        if (!emailOk(_ui.value)) {
            _ui.update { it.copy(error = EMAIL_ERROR) }
            return
        }
        run {
            auth.sendPasswordReset(_ui.value.email)
            _ui.update {
                it.copy(
                    step = SignInStep.CheckEmail,
                    info = "We sent a link to ${it.email}. Open it on this phone to set a new password.",
                )
            }
        }
    }

    fun apple() = run { auth.signInWithApple() }

    fun showError(msg: String) = _ui.update { it.copy(error = msg) }

    private companion object {
        val EMAIL = Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")
        const val EMAIL_ERROR = "Enter a valid email address."
    }
}

@Composable
fun SignInScreen(
    vm: SignInViewModel,
    configured: Boolean,
    onGoogle: () -> Unit,
    onDemo: (() -> Unit)? = null,
) {
    val ui by vm.ui.collectAsStateWithLifecycle()
    SignInContent(ui, vm, configured, onGoogle, onDemo)
}

@Composable
private fun SignInContent(ui: SignInUi, vm: SignInViewModel, configured: Boolean, onGoogle: () -> Unit, onDemo: (() -> Unit)?) {
    val c = Lw.colors
    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(Modifier.widthIn(max = 440.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Spacer(Modifier.height(24.dp))
            Text("Life Wheel", style = LwType.big, color = c.ink)
            Text("Rate the areas of your life and see where to focus.", style = LwType.body, color = c.mut)
            Spacer(Modifier.height(12.dp))

            if (!configured) {
                Text(
                    "This build has no Supabase settings. Add SUPABASE_URL and SUPABASE_ANON_KEY to android/local.properties " +
                        "and rebuild, or build with DEMO=true to try the app with sample data.",
                    style = LwType.small, color = c.acc,
                )
                if (onDemo != null) {
                    OutlinedButton(onClick = onDemo, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                        Text("Try the demo")
                    }
                }
            }

            when (ui.step) {
                SignInStep.Start -> StartStep(ui, vm, configured, onGoogle)
                SignInStep.Code -> CodeStep(ui, vm)
                SignInStep.Password -> PasswordStep(ui, vm)
                SignInStep.CheckEmail -> {
                    ui.info?.let { Text(it, style = LwType.body, color = c.ink) }
                    Button(onClick = vm::back, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                        Text("Back to sign in")
                    }
                }
            }

            ui.error?.let {
                Text(
                    it,
                    style = LwType.body,
                    color = c.acc,
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                )
            }
        }
    }
}

@Composable
private fun StartStep(ui: SignInUi, vm: SignInViewModel, configured: Boolean, onGoogle: () -> Unit) {
    val c = Lw.colors
    // Platform-standard styling: Apple black/white, Google white/outlined.
    Button(
        onClick = vm::apple,
        enabled = configured && !ui.busy,
        shape = ButtonShape,
        colors = ButtonDefaults.buttonColors(containerColor = c.ink, contentColor = c.bg),
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp),
    ) { Text("Continue with Apple", style = LwType.bodyBold) }
    OutlinedButton(
        onClick = onGoogle,
        enabled = configured && !ui.busy,
        shape = ButtonShape,
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp),
    ) {
        Text("G", style = LwType.bodyBold, color = androidx.compose.ui.graphics.Color(0xFF4285F4))
        Text("  Continue with Google", style = LwType.bodyBold, color = c.ink)
    }
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
        HorizontalDivider(Modifier.weight(1f), color = c.line)
        Text("or use email", style = LwType.small, color = c.mut, modifier = Modifier.padding(horizontal = 12.dp))
        HorizontalDivider(Modifier.weight(1f), color = c.line)
    }
    OutlinedTextField(
        value = ui.email,
        onValueChange = vm::setEmail,
        label = { Text("Email") },
        singleLine = true,
        isError = ui.error != null,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
        shape = ButtonShape,
        modifier = Modifier.fillMaxWidth(),
    )
    Button(
        onClick = vm::sendCode,
        enabled = configured && !ui.busy,
        shape = ButtonShape,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
    ) { Text(if (ui.busy) "Sending…" else "Email me a code") }
    OutlinedButton(
        onClick = vm::usePassword,
        enabled = configured && !ui.busy,
        shape = ButtonShape,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
    ) { Text("Use a password") }
}

@Composable
private fun CodeStep(ui: SignInUi, vm: SignInViewModel) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(ui.resendAt) {
        while (System.currentTimeMillis() < ui.resendAt) {
            now = System.currentTimeMillis()
            delay(1000)
        }
        now = System.currentTimeMillis()
    }
    val wait = ((ui.resendAt - now) / 1000).coerceAtLeast(0)
    ui.info?.let { Text(it, style = LwType.body) }
    OutlinedTextField(
        value = ui.code,
        onValueChange = vm::setCode,
        label = { Text("6-digit code") },
        singleLine = true,
        isError = ui.error != null,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
        textStyle = LwType.section.copy(textAlign = TextAlign.Start, letterSpacing = LwType.section.fontSize * 0.3f),
        shape = ButtonShape,
        modifier = Modifier.fillMaxWidth(),
    )
    Button(onClick = vm::verify, enabled = !ui.busy, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text(if (ui.busy) "Checking…" else "Verify")
    }
    TextButton(onClick = vm::sendCode, enabled = wait == 0L && !ui.busy, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text(if (wait > 0) "Resend code (${wait}s)" else "Resend code")
    }
    TextButton(onClick = vm::differentEmail, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text("Use a different email") }
}

@Composable
private fun PasswordStep(ui: SignInUi, vm: SignInViewModel) {
    Text(ui.email, style = LwType.bodyBold)
    OutlinedTextField(
        value = ui.password,
        onValueChange = vm::setPassword,
        label = { Text("Password") },
        singleLine = true,
        isError = ui.error != null,
        visualTransformation = PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
        shape = ButtonShape,
        modifier = Modifier.fillMaxWidth(),
    )
    Button(onClick = vm::signIn, enabled = !ui.busy, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text("Sign in")
    }
    OutlinedButton(onClick = vm::createAccount, enabled = !ui.busy, shape = ButtonShape, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text("Create account")
    }
    Row {
        TextButton(onClick = vm::forgotPassword, enabled = !ui.busy, modifier = Modifier.heightIn(min = 48.dp)) { Text("Forgot password?") }
        Spacer(Modifier.weight(1f))
        TextButton(onClick = vm::back, modifier = Modifier.heightIn(min = 48.dp)) { Text("Use a code instead") }
    }
}

/** Shown after a password-reset link opened the app. */
@Composable
fun NewPasswordScreen(onSave: suspend (String) -> Unit, onCancel: () -> Unit) {
    var pw by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var submit by remember { mutableStateOf(0) }
    LaunchedEffect(submit) {
        if (submit == 0) return@LaunchedEffect
        busy = true
        try {
            onSave(pw)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message ?: "Couldn't change the password."
        } finally {
            busy = false
        }
    }
    Column(Modifier.fillMaxSize().padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Spacer(Modifier.height(24.dp))
        Text("Set a new password", style = LwType.title)
        OutlinedTextField(
            value = pw,
            onValueChange = { pw = it; error = null },
            label = { Text("New password") },
            singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            shape = ButtonShape,
            modifier = Modifier.fillMaxWidth(),
        )
        error?.let { Text(it, color = Lw.colors.acc, style = LwType.body) }
        Button(
            onClick = { if (pw.length < 8) error = "Choose a password of at least 8 characters." else submit++ },
            enabled = !busy,
            shape = ButtonShape,
            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
        ) { Text("Save password") }
        TextButton(onClick = onCancel, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text("Not now") }
    }
}
