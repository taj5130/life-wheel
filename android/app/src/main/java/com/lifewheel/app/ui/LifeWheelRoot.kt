package com.lifewheel.app.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.lifewheel.app.ui.account.AccountScreen
import com.lifewheel.app.ui.areas.AreasScreen
import com.lifewheel.app.ui.checkin.CheckInScreen
import com.lifewheel.app.ui.history.HistoryDetailScreen
import com.lifewheel.app.ui.history.HistoryScreen
import com.lifewheel.app.ui.theme.Lw
import com.lifewheel.app.ui.wheel.WheelScreen
import kotlinx.coroutines.launch

/** Bottom-bar icon: a small wheel with petals of different lengths. */
val WheelIcon: ImageVector by lazy {
    ImageVector.Builder("Wheel", 24.dp, 24.dp, 24f, 24f).apply {
        path(fill = SolidColor(Color.Black)) {
            moveTo(12f, 12f); lineTo(12f, 2.5f)
            arcTo(9.5f, 9.5f, 0f, false, true, 21.03f, 9.06f); close()
            moveTo(12f, 12f); lineTo(18.06f, 13.97f)
            arcTo(6.4f, 6.4f, 0f, false, true, 12f, 18.4f); close()
            moveTo(12f, 12f); lineTo(12f, 19.8f)
            arcTo(7.8f, 7.8f, 0f, false, true, 4.58f, 9.59f); close()
            moveTo(12f, 12f); lineTo(7.89f, 6.35f)
            arcTo(7f, 7f, 0f, false, true, 11.2f, 5.05f); close()
        }
    }.build()
}

private data class Tab(val route: String, val label: String, val icon: ImageVector)

private val tabs = listOf(
    Tab(Routes.WHEEL, "Wheel", WheelIcon),
    Tab(Routes.CHECKIN, "Check-in", Icons.Filled.Edit),
    Tab(Routes.HISTORY, "History", Icons.Filled.DateRange),
    Tab(Routes.AREAS, "Areas", Icons.AutoMirrored.Filled.List),
)

private fun NavHostController.goTab(route: String) {
    navigate(route) {
        popUpTo(graph.findStartDestination().id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

/** The signed-in app: bottom bar with Wheel / Check-in / History / Areas, Account from the Wheel header. */
@Composable
fun MainScaffold(vm: AppViewModel, initialRoute: String? = null, animate: Boolean = true, historyTab: Int = 0) {
    val nav = rememberNavController()
    val snackbar = remember { SnackbarHostState() }
    val backStack by nav.currentBackStackEntryAsState()
    val route = backStack?.destination?.route

    // Open a given route once the navigation graph is in place (used by screenshot tests).
    var initialDone by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(backStack != null) {
        if (backStack != null && !initialDone) {
            initialDone = true
            if (initialRoute != null && initialRoute != Routes.WHEEL) nav.navigate(initialRoute)
        }
    }
    LaunchedEffect(vm) {
        vm.nav.collect { r -> nav.goTab(r) }
    }
    LaunchedEffect(vm) {
        vm.messages.collect { m ->
            launch {
                val res = snackbar.showSnackbar(
                    m.text,
                    actionLabel = if (m.undo != null) "Undo" else null,
                    withDismissAction = m.undo == null,
                    duration = if (m.undo != null) SnackbarDuration.Long else SnackbarDuration.Short,
                )
                if (res == SnackbarResult.ActionPerformed) m.undo?.invoke()
            }
        }
    }

    Scaffold(
        containerColor = Lw.colors.bg,
        snackbarHost = { SnackbarHost(snackbar) },
        bottomBar = {
            NavigationBar(containerColor = Lw.colors.pane) {
                for (t in tabs) {
                    val selected = when (t.route) {
                        Routes.WHEEL -> route == Routes.WHEEL || route == Routes.ACCOUNT
                        Routes.HISTORY -> route == Routes.HISTORY || route == Routes.HISTORY_DETAIL
                        else -> route == t.route
                    }
                    NavigationBarItem(
                        selected = selected,
                        onClick = { nav.goTab(t.route) },
                        icon = { Icon(t.icon, contentDescription = null) },
                        label = { Text(t.label) },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = Lw.colors.pet,
                            selectedTextColor = Lw.colors.pet,
                            indicatorColor = Lw.colors.pet.copy(alpha = 0.14f),
                            unselectedIconColor = Lw.colors.mut,
                            unselectedTextColor = Lw.colors.mut,
                        ),
                    )
                }
            }
        },
    ) { pad ->
        NavHost(nav, startDestination = Routes.WHEEL, modifier = Modifier.padding(pad)) {
            composable(Routes.WHEEL) { WheelScreen(vm, onAccount = { nav.navigate(Routes.ACCOUNT) }, animate = animate) }
            composable(Routes.CHECKIN) { CheckInScreen(vm) }
            composable(Routes.HISTORY) { HistoryScreen(vm, onOpen = { nav.navigate(Routes.historyDetail(it)) }, initialTab = historyTab) }
            composable(Routes.HISTORY_DETAIL) { entry ->
                val id = entry.arguments?.getString("id") ?: ""
                HistoryDetailScreen(vm, id, onBack = { nav.popBackStack() }, animate = animate)
            }
            composable(Routes.AREAS) { AreasScreen(vm) }
            composable(Routes.ACCOUNT) { AccountScreen(vm, onBack = { nav.popBackStack() }) }
        }
    }
}

@Composable
fun LoadingScreen() {
    Surface(Modifier.fillMaxSize(), color = Lw.colors.bg) {
        Box(contentAlignment = Alignment.Center) { CircularProgressIndicator() }
    }
}
