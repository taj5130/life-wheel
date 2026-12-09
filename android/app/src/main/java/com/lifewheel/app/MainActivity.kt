package com.lifewheel.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.lifewheel.app.data.AuthState
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.LoadingScreen
import com.lifewheel.app.ui.MainScaffold
import com.lifewheel.app.ui.auth.NewPasswordScreen
import com.lifewheel.app.ui.auth.SignInScreen
import com.lifewheel.app.ui.auth.SignInViewModel
import com.lifewheel.app.ui.theme.LifeWheelTheme
import com.lifewheel.app.ui.theme.Lw
import io.github.jan.supabase.compose.auth.composable.NativeSignInResult
import io.github.jan.supabase.compose.auth.composable.rememberSignInWithGoogle
import io.github.jan.supabase.compose.auth.composeAuth

class MainActivity : ComponentActivity() {
    private val app get() = application as LifeWheelApplication

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        handleAuthIntent(intent)
        setContent {
            LifeWheelTheme {
                Surface(Modifier.fillMaxSize(), color = Lw.colors.bg) {
                    Root(app)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleAuthIntent(intent)
    }

    /** lifewheel://auth-callback: OAuth (Apple), email confirmation and password-reset links. */
    private fun handleAuthIntent(intent: Intent?) {
        if (intent?.data == null || app.demoMode.value) return
        app.supabaseAuth?.handleDeepLink(intent)
    }
}

@Composable
private fun Root(app: LifeWheelApplication) {
    val demo by app.demoMode.collectAsStateWithLifecycle()
    val (repo, auth) = app.services(demo)
    val vm: AppViewModel = viewModel(key = "app-$demo", factory = viewModelFactory { initializer { AppViewModel(repo, auth) } })
    val signIn: SignInViewModel = viewModel(key = "signin-$demo", factory = viewModelFactory { initializer { SignInViewModel(auth) } })
    val state by auth.state.collectAsStateWithLifecycle()
    val recovery by auth.recovery.collectAsStateWithLifecycle()

    val onGoogle: () -> Unit = if (!demo && app.supabase != null) {
        val google = app.supabase!!.composeAuth.rememberSignInWithGoogle(
            onResult = { r ->
                when (r) {
                    is NativeSignInResult.Error -> signIn.showError("Google sign-in didn't work: ${r.message}")
                    else -> Unit
                }
            },
            fallback = { signIn.showError("Google sign-in isn't set up in this build (GOOGLE_WEB_CLIENT_ID is missing).") },
        )
        val start: () -> Unit = { google.startFlow() }
        start
    } else {
        val demoGoogle: () -> Unit = { app.demoAuth.signInWithGoogle() }
        demoGoogle
    }

    Surface(Modifier.fillMaxSize().safeDrawingPadding(), color = Lw.colors.bg) {
        when {
            state is AuthState.Loading -> LoadingScreen()
            state is AuthState.SignedOut -> SignInScreen(
                signIn,
                configured = auth.configured,
                onGoogle = onGoogle,
                onDemo = if (!auth.configured) ({ app.demoMode.value = true }) else null,
            )
            recovery -> NewPasswordScreen(onSave = { auth.updatePassword(it) }, onCancel = auth::clearRecovery)
            else -> MainScaffold(vm)
        }
    }
}
