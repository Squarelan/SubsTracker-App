package dev.sqdevs.substracker_app

import android.app.Application
import android.net.ConnectivityManager
import android.net.Network
import dev.sqdevs.substracker.data.db.SubsDatabase
import dev.sqdevs.substracker_app.platform.IconOutboxScheduler

class SubsTrackerApplication : Application() {
    lateinit var database: SubsDatabase
        private set
    lateinit var graph: AppGraph
        private set

    override fun onCreate() {
        super.onCreate()
        database = SubsDatabase.get(this)
        graph = AppGraph(this)
        IconOutboxScheduler.enqueue(this, replace = false)
        runCatching {
            val connectivity = getSystemService(ConnectivityManager::class.java)
            connectivity.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    graph.networkAvailable.tryEmit(Unit)
                }
            })
        }
    }
}
