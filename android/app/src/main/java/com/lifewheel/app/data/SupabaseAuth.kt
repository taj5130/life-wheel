package com.lifewheel.app.data

import android.content.Context
import android.content.Intent
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.edit
import com.lifewheel.app.BuildConfig
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.Auth
import io.github.jan.supabase.auth.FlowType
import io.github.jan.supabase.auth.OtpType
import io.github.jan.supabase.auth.SessionManager
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.exception.AuthErrorCode
import io.github.jan.supabase.auth.exception.AuthRestException
import io.github.jan.supabase.auth.exception.AuthWeakPasswordException
import io.github.jan.supabase.auth.handleDeeplinks
import io.github.jan.supabase.auth.providers.Apple
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.providers.builtin.OTP
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.auth.user.UserSession
import io.github.jan.supabase.compose.auth.ComposeAuth
import io.github.jan.supabase.compose.auth.googleNativeLogin
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.exceptions.HttpRequestException
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.Postgrest
import io.github.jan.supabase.postgrest.postgrest
import io.ktor.client.engine.android.Android
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonPrimitive
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

const val AUTH_SCHEME = "lifewheel"
const val AUTH_HOST = "auth-callback"
const val AUTH_REDIRECT = "$AUTH_SCHEME://$AUTH_HOST"

object SupabaseConfig {
    val url: String get() = BuildConfig.SUPABASE_URL
    val anonKey: String get() = BuildConfig.SUPABASE_ANON_KEY
    val googleWebClientId: String get() = BuildConfig.GOOGLE_WEB_CLIENT_ID
    val isConfigured: Boolean get() = url.startsWith("http") && anonKey.isNotBlank()
}

fun buildSupabaseClient(context: Context): SupabaseClient = createSupabaseClient(
    supabaseUrl = SupabaseConfig.url,
    supabaseKey = SupabaseConfig.anonKey,
) {
    httpEngine = Android.create()
    install(Auth) {
        scheme = AUTH_SCHEME
        host = AUTH_HOST
        flowType = FlowType.PKCE
        sessionManager = EncryptedSessionManager(context.applicationContext)
    }
    install(Postgrest)
    install(ComposeAuth) {
        if (SupabaseConfig.googleWebClientId.isNotBlank()) googleNativeLogin(serverClientId = SupabaseConfig.googleWebClientId)
    }
}

/**
 * Stores the Supabase session encrypted with an AES-GCM key held in the Android Keystore,
 * so the refresh token never sits in plain text on disk. Sessions persist across launches.
 */
class EncryptedSessionManager(context: Context) : SessionManager {
    private val prefs = context.getSharedPreferences("lifewheel_session", Context.MODE_PRIVATE)
    private val json = Json { encodeDefaults = true; ignoreUnknownKeys = true }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getEntry(ALIAS, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    override suspend fun saveSession(session: UserSession) {
        val cipher = Cipher.getInstance(TRANSFORM).apply { init(Cipher.ENCRYPT_MODE, key()) }
        val data = cipher.doFinal(json.encodeToString(UserSession.serializer(), session).toByteArray())
        prefs.edit {
            putString("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            putString("data", Base64.encodeToString(data, Base64.NO_WRAP))
        }
    }

    override suspend fun loadSession(): UserSession? {
        val iv = prefs.getString("iv", null) ?: return null
        val data = prefs.getString("data", null) ?: return null
        return try {
            val cipher = Cipher.getInstance(TRANSFORM)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
            json.decodeFromString(UserSession.serializer(), String(cipher.doFinal(Base64.decode(data, Base64.NO_WRAP))))
        } catch (e: Exception) {
            deleteSession()
            null
        }
    }

    override suspend fun deleteSession() {
        prefs.edit { remove("iv"); remove("data") }
    }

    private companion object {
        const val ALIAS = "lifewheel_session_key"
        const val TRANSFORM = "AES/GCM/NoPadding"
    }
}

class SupabaseAuth(
    private val client: SupabaseClient,
    context: Context,
) : AuthGateway {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val prefs = context.getSharedPreferences("lifewheel_auth", Context.MODE_PRIVATE)

    override val configured: Boolean = true

    override val state: StateFlow<AuthState> = client.auth.sessionStatus
        .map { s ->
            when (s) {
                is SessionStatus.Authenticated -> {
                    val user = s.session.user
                    val provider = user?.appMetadata?.get("provider")?.jsonPrimitive?.content ?: "email"
                    AuthState.SignedIn(user?.email ?: "", provider)
                }
                is SessionStatus.NotAuthenticated -> AuthState.SignedOut
                is SessionStatus.Initializing -> AuthState.Loading
                // Keep the user signed in while offline; the session refreshes when the network returns.
                is SessionStatus.RefreshFailure -> AuthState.SignedIn(client.auth.currentUserOrNull()?.email ?: "", "email")
            }
        }
        .stateIn(scope, SharingStarted.Eagerly, AuthState.Loading)

    private val _recovery = MutableStateFlow(false)
    override val recovery: StateFlow<Boolean> = _recovery.asStateFlow()

    /**
     * Passes an auth deep link (lifewheel://auth-callback...) to Supabase. A password-reset link is
     * recognised by `type=recovery` (implicit flow) or, with PKCE, by a reset requested on this device
     * within the last day.
     */
    fun handleDeepLink(intent: Intent) {
        val uri = intent.data ?: return
        if (uri.scheme != AUTH_SCHEME || uri.host != AUTH_HOST) return
        val text = uri.toString()
        val resetAt = prefs.getLong(RESET_KEY, 0L)
        val isRecovery = text.contains("type=recovery") ||
            (uri.getQueryParameter("code") != null && System.currentTimeMillis() - resetAt < 24 * 3600 * 1000L)
        client.handleDeeplinks(intent) { session ->
            if (isRecovery || session.type == "recovery") {
                prefs.edit { remove(RESET_KEY) }
                _recovery.value = true
            }
        }
    }

    override suspend fun signInWithPassword(email: String, password: String) = friendly {
        client.auth.signInWith(Email) {
            this.email = email.trim()
            this.password = password
        }
    }

    override suspend fun signUp(email: String, password: String): SignUpResult = friendly {
        client.auth.signUpWith(Email, redirectUrl = AUTH_REDIRECT) {
            this.email = email.trim()
            this.password = password
        }
        if (client.auth.currentSessionOrNull() != null) SignUpResult.SignedIn else SignUpResult.CheckEmail
    }

    override suspend fun sendEmailCode(email: String) = friendly {
        client.auth.signInWith(OTP, redirectUrl = AUTH_REDIRECT) {
            this.email = email.trim()
            createUser = true
        }
    }

    override suspend fun verifyEmailCode(email: String, code: String) = friendly {
        client.auth.verifyEmailOtp(type = OtpType.Email.EMAIL, email = email.trim(), token = code.trim())
    }

    override suspend fun sendPasswordReset(email: String) = friendly {
        prefs.edit { putLong(RESET_KEY, System.currentTimeMillis()) }
        client.auth.resetPasswordForEmail(email.trim(), redirectUrl = AUTH_REDIRECT)
    }

    override suspend fun updatePassword(password: String) = friendly {
        client.auth.updateUser { this.password = password }
        _recovery.value = false
    }

    override suspend fun signInWithApple() = friendly {
        // Android uses Supabase's Apple OAuth flow in a browser tab; the result returns via the deep link.
        client.auth.signInWith(Apple, redirectUrl = AUTH_REDIRECT)
    }

    override suspend fun signOut() = friendly { client.auth.signOut() }

    override suspend fun deleteAccount() = friendly {
        client.postgrest.rpc("delete_my_account")
        client.auth.signOut()
    }

    override fun clearRecovery() {
        _recovery.value = false
    }

    private companion object {
        const val RESET_KEY = "reset_requested_at"
    }
}

/** An error with a message that can be shown to the user as is. */
class FriendlyException(message: String, cause: Throwable? = null) : Exception(message, cause)

suspend fun <T> friendly(block: suspend () -> T): T = try {
    block()
} catch (e: FriendlyException) {
    throw e
} catch (e: AuthWeakPasswordException) {
    throw FriendlyException("Choose a longer password (at least 8 characters, mixing letters and numbers).", e)
} catch (e: AuthRestException) {
    throw FriendlyException(
        when (e.errorCode) {
            AuthErrorCode.OtpExpired -> "That code is wrong or has expired."
            AuthErrorCode.InvalidCredentials -> "That email and password don't match."
            AuthErrorCode.EmailNotConfirmed -> "Confirm your email first: check your inbox for the link."
            AuthErrorCode.UserAlreadyExists, AuthErrorCode.EmailExists -> "There is already an account with that email. Sign in instead."
            AuthErrorCode.WeakPassword -> "Choose a longer password (at least 8 characters, mixing letters and numbers)."
            AuthErrorCode.SamePassword -> "Choose a password you haven't used before."
            AuthErrorCode.OverEmailSendRateLimit, AuthErrorCode.OverRequestRateLimit ->
                "Too many emails in a short time. Wait a minute and try again."
            AuthErrorCode.EmailAddressInvalid, AuthErrorCode.ValidationFailed -> "Check the email address."
            AuthErrorCode.SignupDisabled -> "New accounts are turned off for this app."
            AuthErrorCode.ProviderDisabled, AuthErrorCode.EmailProviderDisabled -> "This way of signing in is turned off."
            else -> e.errorDescription.ifBlank { "Something went wrong. Try again." }
        },
        e,
    )
} catch (e: HttpRequestException) {
    throw FriendlyException("Can't reach the server. Check your connection and try again.", e)
} catch (e: RestException) {
    throw FriendlyException(e.description ?: "Something went wrong. Try again.", e)
} catch (e: java.io.IOException) {
    throw FriendlyException("Can't reach the server. Check your connection and try again.", e)
}
