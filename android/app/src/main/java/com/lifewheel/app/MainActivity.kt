package com.lifewheel.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Surface
import androidx.compose.ui.Modifier
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.lifewheel.app.ui.AppViewModel
import com.lifewheel.app.ui.DEMO_STORAGE_NOTE
import com.lifewheel.app.ui.MainScaffold
import com.lifewheel.app.ui.STORAGE_NOTE
import com.lifewheel.app.ui.theme.LifeWheelTheme
import com.lifewheel.app.ui.theme.Lw

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val repo = (application as LifeWheelApplication).repository
        setContent {
            LifeWheelTheme {
                val vm: AppViewModel = viewModel(factory = viewModelFactory {
                    initializer {
                        AppViewModel(repo, storageNote = if (BuildConfig.DEMO) DEMO_STORAGE_NOTE else STORAGE_NOTE)
                    }
                })
                Surface(Modifier.fillMaxSize().safeDrawingPadding(), color = Lw.colors.bg) {
                    MainScaffold(vm)
                }
            }
        }
    }
}
