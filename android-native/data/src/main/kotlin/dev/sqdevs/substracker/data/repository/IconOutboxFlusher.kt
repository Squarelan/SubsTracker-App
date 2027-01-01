package dev.sqdevs.substracker.data.repository

import dev.sqdevs.substracker.data.db.IconOutboxEntity
import dev.sqdevs.substracker.data.db.SubsDao
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import dev.sqdevs.substracker.domain.port.ApiResult
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.util.concurrent.ConcurrentHashMap

/** Narrow persistence surface so the outbox flusher is testable without a device. */
interface IconOutboxStore {
    suspend fun pending(serverId: String): List<IconOutboxEntity>
    suspend fun serverIds(): List<String>
    suspend fun delete(id: String)
    suspend fun markAttempt(id: String, error: String)
}

class RoomIconOutboxStore(private val dao: SubsDao) : IconOutboxStore {
    override suspend fun pending(serverId: String): List<IconOutboxEntity> = dao.iconOutbox(serverId)
    override suspend fun serverIds(): List<String> = dao.iconOutboxServerIds()
    override suspend fun delete(id: String) = dao.deleteIconOutbox(id)
    override suspend fun markAttempt(id: String, error: String) = dao.markIconOutboxAttempt(id, error)
}

data class OutboxFlushReport(
    val updated: Map<String, SubscriptionIconState> = emptyMap(),
    val conflicts: Map<String, JsonObject?> = emptyMap(),
    val terminal: Map<String, String> = emptyMap(),
    val retryable: Boolean = false,
    val unauthenticated: Boolean = false,
    val remaining: Int = 0,
)

/**
 * Serial per-instance icon outbox flush shared by foreground refresh, network
 * callbacks and the constrained WorkManager worker. Mutations keep their
 * original mutationId on retry so a timed-out write is confirmed, not replayed.
 */
class IconOutboxFlusher(
    private val store: IconOutboxStore,
    private val putIcon: suspend (
        serverId: String,
        subscriptionId: String,
        expectedRevision: Int,
        mutationId: String,
        icon: SubscriptionIconPreference,
    ) -> ApiResult<SubscriptionIconState>,
    private val json: Json = Json { ignoreUnknownKeys = true; coerceInputValues = true },
) {
    private val locks = ConcurrentHashMap<String, Mutex>()

    suspend fun flush(serverId: String): OutboxFlushReport = locks.getOrPut(serverId) { Mutex() }.withLock {
        val pending = store.pending(serverId)
        var remaining = pending.size
        val updated = LinkedHashMap<String, SubscriptionIconState>()
        val conflicts = LinkedHashMap<String, JsonObject?>()
        val terminal = LinkedHashMap<String, String>()
        var retryable = false
        var unauthenticated = false

        for (item in pending) {
            val icon = runCatching {
                json.decodeFromString(SubscriptionIconPreference.serializer(), item.iconJson)
            }.getOrNull()
            if (icon == null) {
                // Corrupt local payload can never be sent; drop it and surface a terminal error.
                store.delete(item.id)
                remaining--
                terminal[item.subscriptionId] = "本地图标队列数据损坏，已丢弃"
                continue
            }
            when (val result = putIcon(serverId, item.subscriptionId, item.expectedRevision, item.mutationId, icon)) {
                is ApiResult.Success -> {
                    store.delete(item.id)
                    remaining--
                    updated[item.subscriptionId] = result.value
                }
                is ApiResult.Conflict -> {
                    store.markAttempt(item.id, result.message)
                    conflicts[item.subscriptionId] = result.payload
                    // Keep queue order: stop this instance until the user resolves the conflict.
                    break
                }
                ApiResult.Offline, is ApiResult.UnknownWrite -> {
                    store.markAttempt(item.id, resultMessage(result))
                    retryable = true
                    break
                }
                ApiResult.Unauthenticated -> {
                    unauthenticated = true
                    break
                }
                is ApiResult.Invalid -> {
                    // 404/410/422 means the target or payload is permanently rejected; remove the stale write.
                    store.delete(item.id)
                    remaining--
                    terminal[item.subscriptionId] = result.message
                }
                is ApiResult.Failure -> {
                    store.markAttempt(item.id, result.message)
                    if (result.status == 429 || (result.status ?: 0) >= 500) {
                        retryable = true
                        break
                    }
                    terminal[item.subscriptionId] = result.message
                }
                ApiResult.Forbidden -> {
                    store.markAttempt(item.id, "无权限更新图标")
                    terminal[item.subscriptionId] = "无权限更新图标"
                }
                ApiResult.Unsupported -> {
                    store.markAttempt(item.id, "服务端不支持订阅图标")
                    terminal[item.subscriptionId] = "服务端不支持订阅图标"
                }
                is ApiResult.ProtocolError -> {
                    store.markAttempt(item.id, result.message)
                    retryable = true
                    break
                }
            }
        }

        OutboxFlushReport(
            updated = updated,
            conflicts = conflicts,
            terminal = terminal,
            retryable = retryable,
            unauthenticated = unauthenticated,
            remaining = remaining.coerceAtLeast(0),
        )
    }

    private fun resultMessage(result: ApiResult<*>): String = when (result) {
        is ApiResult.UnknownWrite -> result.message
        else -> "网络不可用，待恢复后重试"
    }
}
