package dev.sqdevs.substracker_app

import android.app.Application
import androidx.work.WorkManager
import dev.sqdevs.substracker.data.db.SubsDatabase

class SubsTrackerApplication : Application() {
    lateinit var database: SubsDatabase
        private set
    lateinit var graph: AppGraph
        private set

    override fun onCreate() {
        super.onCreate()
        database = SubsDatabase.get(this)
        graph = AppGraph(this)
    }
}
