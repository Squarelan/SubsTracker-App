package dev.sqdevs.substracker_app

import android.app.Application
import android.content.Context
import dev.sqdevs.substracker.data.db.SubsDatabase
import dev.sqdevs.substracker.data.network.HttpApi
import dev.sqdevs.substracker.data.repository.IconOutboxFlusher
import dev.sqdevs.substracker.data.repository.RoomIconOutboxStore
import dev.sqdevs.substracker.data.store.DataStoreSettingsStore
import dev.sqdevs.substracker.data.store.KeystoreSessionStore
import dev.sqdevs.substracker.data.store.RoomProfileStore
import dev.sqdevs.substracker.domain.port.BackupDocumentGateway
import dev.sqdevs.substracker.domain.port.BiometricGateway
import dev.sqdevs.substracker.domain.port.SchedulerGateway
import dev.sqdevs.substracker.domain.port.UpdateDownloadGateway
import dev.sqdevs.substracker.domain.port.WidgetGateway
import dev.sqdevs.substracker.domain.logic.WidgetSnapshot
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.PermissionState
import dev.sqdevs.substracker.domain.port.SchedulerStatus
import dev.sqdevs.substracker_app.platform.AndroidBiometricGateway
import dev.sqdevs.substracker_app.platform.AndroidSchedulerGateway
import dev.sqdevs.substracker_app.platform.AndroidUpdateDownloadGateway
import dev.sqdevs.substracker_app.platform.LifecycleGuard
import kotlinx.coroutines.flow.MutableSharedFlow

class AppGraph(app: Application) {
    val context: Context = app
    val database: SubsDatabase = SubsDatabase.get(app)
    val dao = database.dao()
    val settings = DataStoreSettingsStore(app)
    val sessions = KeystoreSessionStore(app)
    val profiles = RoomProfileStore(app, dao)
    val http = HttpApi(app, dao, sessions)
    val iconOutboxFlusher = IconOutboxFlusher(RoomIconOutboxStore(dao), http::putIcon)
    val lifecycleGuard = LifecycleGuard()
    val biometric = AndroidBiometricGateway(app)
    val scheduler = AndroidSchedulerGateway(app)
    val updateDownload = AndroidUpdateDownloadGateway(app)
    val widget = object : WidgetGateway {
        override suspend fun update(snapshot: WidgetSnapshot) { NativeWidgetStore.save(app, snapshot) }
        override suspend fun clear(serverId: String?) { NativeWidgetStore.clear(app) }
    }
    val deepLinks = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val networkAvailable = MutableSharedFlow<Unit>(extraBufferCapacity = 8)
    var backupGateway: BackupDocumentGateway? = null
}

object NativeWidgetInstaller {
    fun updateAll(context: Context) {
        val manager = android.appwidget.AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(android.content.ComponentName(context, SubsTrackerSmallWidgetProvider::class.java))
        if (ids.isNotEmpty()) SubsTrackerSmallWidgetProvider().onUpdate(context, manager, ids)
        val medium = manager.getAppWidgetIds(android.content.ComponentName(context, SubsTrackerMediumWidgetProvider::class.java))
        if (medium.isNotEmpty()) SubsTrackerMediumWidgetProvider().onUpdate(context, manager, medium)
    }
}
