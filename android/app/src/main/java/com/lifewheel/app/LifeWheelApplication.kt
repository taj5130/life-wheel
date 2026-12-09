package com.lifewheel.app

import android.app.Application
import com.lifewheel.app.data.AuthGateway
import com.lifewheel.app.data.AuthState
import com.lifewheel.app.data.DemoAuth
import com.lifewheel.app.data.DemoRepository
import com.lifewheel.app.data.FriendlyException
import com.lifewheel.app.data.LifeWheelRepository
import com.lifewheel.app.data.SignUpResult
import com.lifewheel.app.data.SupabaseAuth
import com.lifewheel.app.data.SupabaseConfig
import com.lifewheel.app.data.SupabaseRepository
import com.lifewheel.app.data.buildSupabaseClient
import io.github.jan.supabase.SupabaseClient
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Holds the app's services. DEMO builds (or "Try the demo") use in-memory data. */
class LifeWheelApplication : Application() {
    val supabase: SupabaseClient? by lazy { if (SupabaseConfig.isConfigured) buildSupabaseClient(this) else null }
    val supabaseAuth: SupabaseAuth? by lazy { supabase?.let { SupabaseAuth(it, this) } }

    private val demoRepo by lazy { DemoRepository() }
    val demoAuth by lazy { DemoAuth(signedIn = true) }

    /** True when the in-memory demo is in use. */
    val demoMode = MutableStateFlow(BuildConfig.DEMO)

    fun services(demo: Boolean): Pair<LifeWheelRepository, AuthGateway> {
        if (demo) return demoRepo to demoAuth
        val client = supabase ?: return demoRepo to UnconfiguredAuth
        return SupabaseRepository(client) to supabaseAuth!!
    }
}

/** Used when SUPABASE_URL / SUPABASE_ANON_KEY are missing: always signed out, explains what to set. */
object UnconfiguredAuth : AuthGateway {
    private fun fail(): Nothing = throw FriendlyException("Supabase is not configured in this build.")
    override val state: StateFlow<AuthState> = MutableStateFlow(AuthState.SignedOut)
    override val recovery: StateFlow<Boolean> = MutableStateFlow(false)
    override val configured = false
    override suspend fun signInWithPassword(email: String, password: String) = fail()
    override suspend fun signUp(email: String, password: String): SignUpResult = fail()
    override suspend fun sendEmailCode(email: String) = fail()
    override suspend fun verifyEmailCode(email: String, code: String) = fail()
    override suspend fun sendPasswordReset(email: String) = fail()
    override suspend fun updatePassword(password: String) = fail()
    override suspend fun signInWithApple() = fail()
    override suspend fun signOut() = Unit
    override suspend fun deleteAccount() = fail()
    override fun clearRecovery() = Unit
}
