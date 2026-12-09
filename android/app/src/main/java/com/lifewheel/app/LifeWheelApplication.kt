package com.lifewheel.app

import android.app.Application
import com.lifewheel.app.data.DemoRepository
import com.lifewheel.app.data.LifeWheelRepository
import com.lifewheel.app.data.RoomRepository
import com.lifewheel.app.data.room.LifeWheelDatabase

/** Holds the app's one repository: Room on the device, or in-memory sample data for DEMO builds. */
class LifeWheelApplication : Application() {
    val repository: LifeWheelRepository by lazy {
        if (BuildConfig.DEMO) DemoRepository() else RoomRepository(LifeWheelDatabase.open(this))
    }
}
