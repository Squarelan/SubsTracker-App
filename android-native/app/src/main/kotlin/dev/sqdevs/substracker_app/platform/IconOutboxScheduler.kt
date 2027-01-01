package dev.sqdevs.substracker_app.platform

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import dev.sqdevs.substracker_app.SubsTrackerApplication
import java.util.concurrent.TimeUnit

/**
 * Constrained background retry for the Room icon outbox. WorkManager wakes only
 * on a connected network (not just validated internet, so self-hosted LAN works).
 */
object IconOutboxScheduler {
    const val WORK_NAME = "icon_outbox_flush"

    fun enqueue(context: Context, replace: Boolean) {
        val request = OneTimeWorkRequestBuilder<IconOutboxWorker>()
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build()
            )
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .addTag("icon-outbox")
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            WORK_NAME,
            if (replace) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP,
            request,
        )
    }
}

class IconOutboxWorker(
    appContext: Context,
    params: WorkerParameters,
) : CoroutineWorker(appContext, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as? SubsTrackerApplication ?: return Result.success()
        val graph = app.graph
        var retryable = false
        for (serverId in graph.dao.iconOutboxServerIds()) {
            // No live session means the queue is frozen for that instance; login/refresh will resume it.
            if (graph.sessions.readSession(serverId) == null) continue
            val report = graph.iconOutboxFlusher.flush(serverId)
            if (report.retryable) retryable = true
        }
        return if (retryable) Result.retry() else Result.success()
    }
}
