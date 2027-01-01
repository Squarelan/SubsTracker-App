package dev.sqdevs.substracker.data

import dev.sqdevs.substracker.data.db.IconOutboxEntity
import dev.sqdevs.substracker.data.repository.IconOutboxFlusher
import dev.sqdevs.substracker.data.repository.IconOutboxStore
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import dev.sqdevs.substracker.domain.port.ApiResult
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class FakeOutboxStore(initial: List<IconOutboxEntity>) : IconOutboxStore {
    val items = initial.toMutableList()
    val attempts = mutableMapOf<String, String>()
    override suspend fun pending(serverId: String): List<IconOutboxEntity> =
        items.filter { it.serverId == serverId }.sortedBy { it.createdAt }
    override suspend fun serverIds(): List<String> = items.map { it.serverId }.distinct()
    override suspend fun delete(id: String) { items.removeAll { it.id == id } }
    override suspend fun markAttempt(id: String, error: String) { attempts[id] = error }
}

class IconOutboxFlusherTest {
    private val json = Json { ignoreUnknownKeys = true }
    private val icon = SubscriptionIconPreference(1, "character", "云", "purple")
    private val iconJson = json.encodeToString(icon)
    private fun item(id: String, sub: String, revision: Int = 7) =
        IconOutboxEntity(id, "srv-a", sub, revision, "mut-$id", iconJson, createdAt = id.hashCode().toLong())

    @Test fun successConfirmsOriginalMutationAndUpdatesState() = runTest {
        val store = FakeOutboxStore(listOf(item("o1", "sub-1")))
        var seenMutation: String? = null
        var seenRevision = -1
        val flusher = IconOutboxFlusher(store, { _, _, revision, mutationId, _ ->
            seenMutation = mutationId
            seenRevision = revision
            ApiResult.Success(SubscriptionIconState(8, icon))
        })
        val report = flusher.flush("srv-a")
        assertEquals("mut-o1", seenMutation)
        assertEquals(7, seenRevision)
        assertEquals(8, report.updated["sub-1"]?.revision)
        assertEquals(0, report.remaining)
        assertTrue(store.items.isEmpty())
        assertFalse(report.retryable)
    }

    @Test fun unknownWriteRetriesWithSameMutationId() = runTest {
        val store = FakeOutboxStore(listOf(item("o1", "sub-1")))
        val seen = mutableListOf<String>()
        var land = false
        val flusher = IconOutboxFlusher(store, { _, _, _, mutationId, _ ->
            seen += mutationId
            if (land) ApiResult.Success(SubscriptionIconState(8, icon))
            else ApiResult.UnknownWrite("请求结果未知，请回读核对")
        })
        val first = flusher.flush("srv-a")
        assertTrue(first.retryable)
        assertEquals(1, first.remaining)
        assertEquals(1, store.items.size)
        assertEquals("请求结果未知，请回读核对", store.attempts["o1"])
        land = true
        val second = flusher.flush("srv-a")
        assertEquals(listOf("mut-o1", "mut-o1"), seen)
        assertEquals(0, second.remaining)
        assertTrue(store.items.isEmpty())
    }

    @Test fun conflictStopsInstanceQueueAndPreservesOrder() = runTest {
        val store = FakeOutboxStore(listOf(item("o1", "sub-1"), item("o2", "sub-2")))
        val called = mutableListOf<String>()
        val payload = buildJsonObject {
            put("message", "版本冲突")
            put("current", buildJsonObject {
                put("revision", 9)
                put("icon", buildJsonObject { put("mode", "auto") })
            })
        }
        val flusher = IconOutboxFlusher(store, { _, subId, _, _, _ ->
            called += subId
            ApiResult.Conflict("版本冲突", payload)
        })
        val report = flusher.flush("srv-a")
        assertEquals(listOf("sub-1"), called)
        assertNotNull(report.conflicts["sub-1"])
        assertEquals(2, report.remaining)
        assertEquals(2, store.items.size)
        assertFalse(report.retryable)
    }

    @Test fun invalidTargetDropsStaleWrite() = runTest {
        val store = FakeOutboxStore(listOf(item("o1", "sub-1")))
        val flusher = IconOutboxFlusher(store, { _, _, _, _, _ -> ApiResult.Invalid(message = "资源不存在或已被删除") })
        val report = flusher.flush("srv-a")
        assertEquals("资源不存在或已被删除", report.terminal["sub-1"])
        assertEquals(0, report.remaining)
        assertTrue(store.items.isEmpty())
    }

    @Test fun corruptLocalPayloadIsDroppedWithoutNetwork() = runTest {
        val bad = IconOutboxEntity("o1", "srv-a", "sub-1", 7, "mut-o1", "not-json", createdAt = 1)
        val store = FakeOutboxStore(listOf(bad))
        var called = false
        val flusher = IconOutboxFlusher(store, { _, _, _, _, _ ->
            called = true
            ApiResult.Success(SubscriptionIconState(8, icon))
        })
        val report = flusher.flush("srv-a")
        assertFalse(called)
        assertTrue(report.terminal.containsKey("sub-1"))
        assertTrue(store.items.isEmpty())
    }

    @Test fun rateLimitIsRetryableButForbiddenIsTerminal() = runTest {
        val store = FakeOutboxStore(listOf(item("o1", "sub-1")))
        val rate = IconOutboxFlusher(store, { _, _, _, _, _ -> ApiResult.Failure("请求过于频繁", 429) })
        val first = rate.flush("srv-a")
        assertTrue(first.retryable)
        assertEquals(1, store.items.size)

        val forbidden = IconOutboxFlusher(store, { _, _, _, _, _ -> ApiResult.Forbidden })
        val second = forbidden.flush("srv-a")
        assertFalse(second.retryable)
        assertEquals("无权限更新图标", second.terminal["sub-1"])
        assertEquals(1, store.items.size)
    }

    @Test fun serverIdsAreDistinctAndUnauthenticatedStops() = runTest {
        val second = item("o2", "sub-2").copy(serverId = "srv-b")
        val store = FakeOutboxStore(listOf(item("o1", "sub-1"), second))
        assertEquals(listOf("srv-a", "srv-b"), store.serverIds())
        var calls = 0
        val flusher = IconOutboxFlusher(store, { _, _, _, _, _ ->
            calls++
            ApiResult.Unauthenticated
        })
        val report = flusher.flush("srv-a")
        assertTrue(report.unauthenticated)
        assertEquals(1, calls)
        assertEquals(2, store.items.size)
    }
}
