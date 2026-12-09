package com.lifewheel.app.screenshots

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performScrollToIndex
import com.github.takahirom.roborazzi.RobolectricDeviceQualifiers
import com.github.takahirom.roborazzi.captureRoboImage
import com.lifewheel.app.data.DemoAuth
import com.lifewheel.app.data.DemoData
import com.lifewheel.app.data.DemoRepository
import com.lifewheel.app.data.Snapshot
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.MainScaffold
import com.lifewheel.app.ui.Routes
import com.lifewheel.app.ui.auth.SignInScreen
import com.lifewheel.app.ui.auth.SignInViewModel
import com.lifewheel.app.ui.theme.LifeWheelTheme
import com.lifewheel.app.ui.theme.Lw
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.time.LocalDate

/**
 * Renders each main screen with the demo data, light and dark, at phone size (Pixel 7).
 * Record PNGs with `./gradlew recordRoborazziDebug`; they land in app/build/outputs/roborazzi/.
 */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = RobolectricDeviceQualifiers.Pixel7)
class ScreenshotTest(private val dark: Boolean) {

    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "dark={0}")
        fun params() = listOf(arrayOf<Any>(false), arrayOf<Any>(true))
    }

    @get:Rule
    val compose = createComposeRule()

    private val today = LocalDate.of(2026, 12, 9)

    private fun vm(snapshot: Snapshot = DemoData.snapshot()) =
        AppViewModel(DemoRepository(snapshot), DemoAuth(), today = { today }, initial = snapshot)

    private fun shot(name: String, after: () -> Unit = {}, content: @Composable () -> Unit) {
        if (dark) RuntimeEnvironment.setQualifiers("+night")
        compose.setContent {
            LifeWheelTheme(dark = dark) {
                Surface(Modifier.fillMaxSize(), color = Lw.colors.bg) { content() }
            }
        }
        compose.waitForIdle()
        after()
        compose.waitForIdle()
        compose.onRoot().captureRoboImage("build/outputs/roborazzi/${name}_${if (dark) "dark" else "light"}.png")
    }

    @Test fun signIn() = shot("01_sign_in") {
        SignInScreen(SignInViewModel(DemoAuth(signedIn = false)), configured = true, onGoogle = {})
    }

    @Test fun wheel() = shot("02_wheel") { MainScaffold(vm(), animate = false) }

    @Test fun wheelFocus() = shot("03_wheel_focus", after = {
        compose.onNode(hasScrollToIndexAction()).performScrollToIndex(5)
    }) { MainScaffold(vm(), animate = false) }

    @Test fun wheelDrilled() {
        val m = vm()
        m.setRoot("sleep")
        shot("04_wheel_drilled_sleep") { MainScaffold(m, animate = false) }
    }

    @Test fun checkIn() = shot("05_check_in") { MainScaffold(vm(), initialRoute = Routes.CHECKIN) }

    @Test fun history() = shot("06_history") { MainScaffold(vm(), initialRoute = Routes.HISTORY) }

    @Test fun historyDetail() = shot("07_history_detail") {
        MainScaffold(vm(), initialRoute = Routes.historyDetail("demo-4"), animate = false)
    }

    @Test fun trends() = shot("08_trends") { MainScaffold(vm(), initialRoute = Routes.HISTORY, historyTab = 1) }

    @Test fun areas() = shot("09_areas") { MainScaffold(vm(), initialRoute = Routes.AREAS) }

    @Test fun account() = shot("10_account") { MainScaffold(vm(), initialRoute = Routes.ACCOUNT) }

    @Test fun emptyAreas() = shot("11_empty") { MainScaffold(vm(Snapshot(emptyList(), emptyList())), animate = false) }

    @Test fun noCheckIns() = shot("12_no_check_ins") {
        MainScaffold(vm(Snapshot(DemoData.areas(), emptyList())), animate = false)
    }
}
