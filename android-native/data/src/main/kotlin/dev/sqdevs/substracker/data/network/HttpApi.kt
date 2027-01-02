package dev.sqdevs.substracker.data.network

import android.content.Context
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.db.SubsDao
import dev.sqdevs.substracker.data.store.KeystoreSessionStore
import dev.sqdevs.substracker.domain.logic.MODES_HEADER
import dev.sqdevs.substracker.domain.model.AppUpdateInfo
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.ExpenseSlice
import dev.sqdevs.substracker.domain.model.IconRestoreStats
import dev.sqdevs.substracker.domain.model.NotifyLogEntry
import dev.sqdevs.substracker.domain.model.NotifyLogsPage
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.RestoreResult
import dev.sqdevs.substracker.domain.model.SafeConfig
import dev.sqdevs.substracker.domain.model.SchedulerLogEntry
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionHistoryPage
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.AuthApi
import dev.sqdevs.substracker.domain.port.BootstrapApi
import dev.sqdevs.substracker.domain.port.ConfigApi
import dev.sqdevs.substracker.domain.port.DashboardApi
import dev.sqdevs.substracker.domain.port.LogsApi
import dev.sqdevs.substracker.domain.port.SessionStore
import dev.sqdevs.substracker.domain.port.SubscriptionApi
import dev.sqdevs.substracker.domain.port.UpdateGateway
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import java.net.SocketTimeoutException
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

class HttpApi(
    private val context: Context? = null,
    private val dao: SubsDao,
    private val sessions: SessionStore = KeystoreSessionStore(requireNotNull(context)),
) : AuthApi, BootstrapApi, SubscriptionApi, ConfigApi, DashboardApi, LogsApi, UpdateGateway {

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true; encodeDefaults = true; explicitNulls = false }
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .followRedirects(false)
        .followSslRedirects(false)
        .retryOnConnectionFailure(false)
        .build()
    private val isolatedClient: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()
    private val refreshLocks = ConcurrentHashMap<String, Mutex>()
    private val refreshInFlight = ConcurrentHashMap<String, kotlinx.coroutines.Job>()
    private val refreshResults = ConcurrentHashMap<String, AuthSession?>()

    private suspend fun profile(serverId: String): ServerProfile? = dao.profile(serverId)?.let {
        ServerProfile(it.id, it.name, it.baseUrl, it.username, it.lastSyncedAt)
    }

    private fun validBaseUrl(raw: String): String? {
        val normalized = ServerProfile.normalizeBaseUrl(raw)
        if (normalized.isEmpty()) return null
        val url = normalized.toHttpUrlOrNull() ?: return null
        if (url.username.isNotEmpty() || url.password.isNotEmpty()) return null
        if (url.query != null || url.fragment != null) return null
        if (url.scheme != "http" && url.scheme != "https") return null
        return normalized
    }

    private suspend fun token(serverId: String): AuthSession? = sessions.readSession(serverId)

    private fun needsRefresh(session: AuthSession): Boolean {
        val expires = session.expiresAt?.let { runCatching { Instant.parse(it) }.getOrNull() }
            ?: return true
        return expires.isBefore(Instant.now().plusSeconds(15L * 86400L))
    }

    private suspend fun maybeRefresh(serverId: String, session: AuthSession) {
        if (!needsRefresh(session)) return
        val lock = refreshLocks.getOrPut(serverId) { Mutex() }
        if (refreshInFlight[serverId]?.isActive == true) {
            refreshInFlight[serverId]?.join(); return
        }
        lock.withLock {
            val latest = sessions.readSession(serverId) ?: return
            if (!needsRefresh(latest)) return
            refreshLocked(serverId, latest)
        }
    }

    private suspend fun refreshLocked(serverId: String, session: AuthSession): AuthSession? {
        val p = profile(serverId) ?: return null
        val url = (validBaseUrl(p.baseUrl) + "/api/auth/refresh").toHttpUrlOrNull() ?: return null
        val request = Request.Builder().url(url)
            .header("Authorization", "Bearer ${session.token}")
            .header("Accept", "application/json")
            .post(ByteArray(0).toRequestBody(JSON_MEDIA))
            .build()
        val response = runCatching { client.newCall(request).execute() }.getOrNull() ?: return null
        response.use {
            if (!it.isSuccessful) return null
            val body = it.body?.string() ?: return null
            val obj = runCatching { json.parseToJsonElement(body).jsonObject }.getOrNull() ?: return null
            if (obj["success"]?.jsonPrimitive?.booleanOrNull != true) return null
            val token = obj["token"]?.jsonPrimitive?.contentOrNull ?: return null
            val latest = sessions.readSession(serverId)
            if (latest?.token != session.token) return latest
            val fresh = parseSession(obj)
            if (!sessions.saveSession(serverId, fresh)) return null
            return fresh
        }
    }

    private fun parseSession(obj: JsonObject): AuthSession {
        val ttl = obj["expiresInSeconds"]?.jsonPrimitive?.intOrNull ?: 2_592_000
        val expiresAt = obj["expiresAt"]?.jsonPrimitive?.contentOrNull
            ?: Instant.now().plusSeconds(ttl.toLong()).toString()
        return AuthSession(obj["token"]?.jsonPrimitive?.contentOrNull ?: "", expiresAt, ttl)
    }

    private sealed class RawOutcome {
        data class Http(val code: Int, val body: String?) : RawOutcome()
        data class Io(val message: String, val timeout: Boolean = false) : RawOutcome()
    }

    private suspend fun raw(
        serverId: String?,
        method: String,
        path: String,
        body: JsonElement? = null,
        query: Map<String, String?> = emptyMap(),
        headers: Map<String, String> = emptyMap(),
        skipAuth: Boolean = false,
        presetToken: String? = null,
        timeoutSeconds: Long? = null,
    ): RawOutcome = withContext(Dispatchers.IO) {
        val baseUrl: String
        val token: String?
        if (skipAuth) {
            baseUrl = settingsBaseUrl ?: return@withContext RawOutcome.Io("服务器地址无效")
            token = null
        } else {
            val p = profile(serverId ?: return@withContext RawOutcome.Io("未知实例"))
                ?: return@withContext RawOutcome.Io("实例不存在")
            baseUrl = validBaseUrl(p.baseUrl) ?: return@withContext RawOutcome.Io("服务器地址无效")
            var session = if (presetToken != null) null else token(serverId)
            if (presetToken == null && session != null) {
                maybeRefresh(serverId, session)
                session = token(serverId) ?: session
            }
            token = presetToken ?: session?.token
        }
        val base = (baseUrl + path).toHttpUrlOrNull() ?: return@withContext RawOutcome.Io("服务器地址无效")
        val builder = base.newBuilder()
        query.forEach { (k, v) -> if (v != null) builder.addQueryParameter(k, v) }
        val reqBuilder = Request.Builder().url(builder.build())
            .header("Accept", "application/json")
            .header(MODES_HEADER, "1")
        headers.forEach { (k, v) -> reqBuilder.header(k, v) }
        if (!token.isNullOrBlank()) reqBuilder.header("Authorization", "Bearer $token")
        val media = JSON_MEDIA
        val requestBody = when (method) {
            "GET", "DELETE" -> null
            else -> (body?.toString() ?: "{}").toRequestBody(media)
        }
        reqBuilder.method(method, requestBody)
        val callClient = if (timeoutSeconds != null) client.newBuilder().readTimeout(timeoutSeconds, TimeUnit.SECONDS).callTimeout(timeoutSeconds, TimeUnit.SECONDS).build() else client
        runCatching { callClient.newCall(reqBuilder.build()).execute() }.fold(
            onSuccess = { response: Response ->
                response.use { RawOutcome.Http(it.code, it.body?.string()) }
            },
            onFailure = { e: Throwable ->
                RawOutcome.Io(e.message ?: "网络连接失败", e is SocketTimeoutException || e is IOException && e.message?.contains("timeout", true) == true)
            }
        )
    }

    private var settingsBaseUrl: String? = null
    fun isolatedBaseUrl(url: String) { settingsBaseUrl = validBaseUrl(url) }

    private suspend fun <T> execute(
        serverId: String?,
        method: String,
        path: String,
        body: JsonElement? = null,
        query: Map<String, String?> = emptyMap(),
        skipAuth: Boolean = false,
        presetToken: String? = null,
        write: Boolean = false,
        timeoutSeconds: Long? = null,
        parse: suspend (JsonElement) -> ApiResult<T>,
    ): ApiResult<T> {
        val outcome = raw(serverId, method, path, body, query, skipAuth = skipAuth, presetToken = presetToken, timeoutSeconds = timeoutSeconds)
        return when (outcome) {
            is RawOutcome.Io -> if (write && outcome.timeout) ApiResult.UnknownWrite("请求结果未知，请回读核对") else ApiResult.Offline
            is RawOutcome.Http -> {
                val code = outcome.code
                val parsed = outcome.body?.let { runCatching { json.parseToJsonElement(it) }.getOrNull() }
                when {
                    code == 401 -> ApiResult.Unauthenticated
                    code == 403 -> ApiResult.Forbidden
                    code == 404 -> ApiResult.Invalid(message = "资源不存在或已被删除")
                    code == 410 -> ApiResult.Invalid(message = "资源已过期或不可用")
                    code == 422 -> ApiResult.Invalid(message = parsed?.objOrNull()?.str("message") ?: "请求参数不合法")
                    code == 409 -> {
                        val msg = parsed?.objOrNull()?.str("message") ?: "版本冲突"
                        ApiResult.Conflict(msg, parsed?.objOrNull())
                    }
                    code == 429 -> ApiResult.Failure(parsed?.objOrNull()?.str("message") ?: "请求过于频繁，请稍后再试", 429)
                    code == 503 -> if (write) ApiResult.UnknownWrite("服务暂时不可用，写入结果待核对") else ApiResult.Failure("服务暂时不可用", 503)
                    code in 500..599 -> if (write) ApiResult.UnknownWrite("服务器错误，写入结果待核对") else ApiResult.Failure("服务器错误 ($code)", code)
                    code in 300..399 -> ApiResult.ProtocolError("检测到跨源跳转，已拒绝携带凭据")
                    code !in 200..299 -> ApiResult.Failure(parsed?.objOrNull()?.str("message") ?: "请求失败 (HTTP $code)", code)
                    parsed == null -> ApiResult.ProtocolError("服务端返回了非 JSON 响应，请检查地址")
                    else -> {
                        if (parsed is JsonObject && parsed["success"]?.jsonPrimitive?.booleanOrNull == false) {
                            val msg = parsed.str("message") ?: "操作失败"
                            if (write && (msg.contains("冲突") || msg.contains("revision"))) ApiResult.Conflict(msg, parsed)
                            else ApiResult.Invalid(message = msg)
                        } else parse(parsed)
                    }
                }
            }
        }
    }

    private fun JsonElement.objOrNull(): JsonObject? = this as? JsonObject
    private fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull
    private fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull
    private fun JsonObject.int(key: String): Int? = (this[key] as? JsonPrimitive)?.intOrNull
    private fun JsonObject.dbl(key: String): Double? = (this[key] as? JsonPrimitive)?.doubleOrNull
    private fun JsonObject.long(key: String): Long? = (this[key] as? JsonPrimitive)?.longOrNull

    private fun decodeSubscription(el: JsonElement): Subscription? {
        val obj = el as? JsonObject ?: return null
        return runCatching { json.decodeFromJsonElement(Subscription.serializer(), obj) }.getOrNull()
    }

    private fun envelopeData(el: JsonElement): JsonElement? = when (el) {
        is JsonObject -> el["data"] ?: el
        else -> null
    }

    // ---------- Auth ----------
    override suspend fun login(baseUrl: String, username: String, password: String): ApiResult<AuthSession> {
        val normalized = validBaseUrl(baseUrl) ?: return ApiResult.Invalid("baseUrl", "请输入有效的服务器地址")
        val body = buildJsonObject {
            put("username", username.trim()); put("password", password); put("returnToken", true)
        }
        return when (val o = rawWithBase(normalized, body)) {
            is RawOutcome.Io -> ApiResult.Offline
            is RawOutcome.Http -> {
                val parsed = o.body?.let { runCatching { json.parseToJsonElement(it) }.getOrNull() }
                val obj = parsed as? JsonObject
                when {
                    o.code == 401 || obj?.bool("success") == false -> ApiResult.Invalid(message = obj?.str("message") ?: "用户名或密码错误")
                    o.code == 429 -> ApiResult.Failure(obj?.str("message") ?: "登录尝试过多，请 5 分钟后再试", 429)
                    o.code !in 200..299 -> ApiResult.Failure(obj?.str("message") ?: "连接服务器失败，请检查地址与网络", o.code)
                    obj == null -> ApiResult.ProtocolError("服务端返回了非 JSON 响应，请检查地址")
                    else -> {
                        val tok = obj.str("token")
                        if (tok.isNullOrEmpty()) ApiResult.ProtocolError("服务端未返回 Bearer Token，请先升级 SubsTracker 后端")
                        else ApiResult.Success(parseSession(obj))
                    }
                }
            }
        }
    }

    private suspend fun rawWithBase(baseUrl: String, body: JsonObject): RawOutcome = withContext(Dispatchers.IO) {
        val url = (baseUrl + "/api/login").toHttpUrlOrNull() ?: return@withContext RawOutcome.Io("服务器地址无效")
        val request = Request.Builder().url(url)
            .header("Accept", "application/json")
            .header("Content-Type", "application/json")
            .header("X-Auth-Mode", "bearer")
            .post(body.toString().toRequestBody(JSON_MEDIA))
            .build()
        runCatching { isolatedClient.newCall(request).execute() }.fold(
            onSuccess = { r -> r.use { RawOutcome.Http(it.code, it.body?.string()) } },
            onFailure = { RawOutcome.Io(it.message ?: "网络连接失败") },
        )
    }

    override suspend fun logout(serverId: String) {
        val current = token(serverId)
        sessions.clearSession(serverId)
        if (current != null) {
            raw(serverId, "POST", "/api/logout", presetToken = current.token, timeoutSeconds = 5)
        }
    }

    override suspend fun checkVersion(serverId: String): ApiResult<String> = execute(serverId, "GET", "/api/version") { el ->
        val obj = el as? JsonObject
        val v = obj?.str("version") ?: obj?.objOrNull()?.str("version")
        if (v != null) ApiResult.Success(v) else ApiResult.ProtocolError("版本响应格式异常")
    }

    // ---------- Bootstrap ----------
    override suspend fun fetchBootstrap(serverId: String): ApiResult<BootstrapData> = execute(serverId, "GET", "/api/mobile/bootstrap") { el ->
        val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("首屏数据格式异常")
        if (obj.bool("success") != true || obj["data"] !is JsonObject) return@execute ApiResult.ProtocolError("首屏数据格式异常")
        val data = obj["data"] as JsonObject
        val decoded = runCatching { json.decodeFromJsonElement(BootstrapData.serializer(), data) }.getOrNull()
            ?: return@execute ApiResult.ProtocolError("首屏数据解析失败")
        ApiResult.Success(decoded)
    }

    override suspend fun cached(serverId: String): BootstrapData? {
        val payload = dao.cache(serverId, "bootstrap")?.json ?: return null
        return runCatching { json.decodeFromString(BootstrapData.serializer(), payload) }.getOrNull()
    }

    override suspend fun saveCache(serverId: String, data: BootstrapData) {
        dao.putCache(CacheEntity(serverId, "bootstrap", json.encodeToString(data), System.currentTimeMillis()))
    }

    // ---------- Subscriptions ----------
    override suspend fun list(serverId: String): ApiResult<List<Subscription>> = execute(serverId, "GET", "/api/subscriptions") { el ->
        val arr = el as? JsonArray ?: return@execute ApiResult.ProtocolError("订阅数据格式异常")
        val list = arr.mapNotNull { decodeSubscription(it) }
        ApiResult.Success(list)
    }

    override suspend fun get(serverId: String, id: String): ApiResult<Subscription> = execute(serverId, "GET", "/api/subscriptions/${enc(id)}") { el ->
        val sub = decodeSubscription(el)
        if (sub != null) ApiResult.Success(sub) else ApiResult.ProtocolError("订阅数据格式异常")
    }

    override suspend fun create(serverId: String, payload: JsonObject): ApiResult<Subscription> = execute(serverId, "POST", "/api/subscriptions", body = payload, write = true) { el ->
        val obj = el as? JsonObject
        val sub = (obj?.get("subscription") as? JsonObject)?.let { decodeSubscription(it) }
        if (obj?.bool("success") == true && sub != null) ApiResult.Success(sub)
        else ApiResult.Invalid(message = obj?.str("message") ?: "创建失败")
    }

    override suspend fun update(serverId: String, id: String, payload: JsonObject): ApiResult<Subscription> = execute(serverId, "PUT", "/api/subscriptions/${enc(id)}", body = payload, write = true) { el ->
        val obj = el as? JsonObject
        val sub = (obj?.get("subscription") as? JsonObject)?.let { decodeSubscription(it) }
        if (obj?.bool("success") == true && sub != null) ApiResult.Success(sub)
        else ApiResult.Invalid(message = obj?.str("message") ?: "更新失败")
    }

    override suspend fun delete(serverId: String, id: String): ApiResult<Unit> = execute(serverId, "DELETE", "/api/subscriptions/${enc(id)}", write = true) { el ->
        val obj = el as? JsonObject
        if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "删除失败") else ApiResult.Success(Unit)
    }

    override suspend fun history(serverId: String, state: String, cursor: String?, query: String?, limit: Int): ApiResult<SubscriptionHistoryPage> =
        execute(serverId, "GET", "/api/subscription-history", query = mapOf(
            "state" to state, "limit" to limit.toString(), "cursor" to cursor, "q" to query
        )) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("历史数据格式异常")
            val items = (obj["items"] as? JsonArray)?.mapNotNull { decodeSubscription(it) } ?: emptyList()
            ApiResult.Success(SubscriptionHistoryPage(
                state = obj.str("state") ?: state,
                items = items,
                nextCursor = obj.str("nextCursor"),
                serverNow = obj.str("serverNow"),
                retentionDays = obj.int("retentionDays") ?: 7,
                timezone = obj.str("timezone") ?: "Asia/Shanghai",
            ))
        }

    override suspend fun restore(serverId: String, id: String, expectedRevision: Int, mutationId: String): ApiResult<Subscription> =
        execute(serverId, "POST", "/api/subscriptions/${enc(id)}/restore", body = buildJsonObject {
            put("expectedRevision", expectedRevision); put("mutationId", mutationId)
        }, write = true) { el ->
            val obj = el as? JsonObject
            val sub = (obj?.get("subscription") as? JsonObject)?.let { decodeSubscription(it) }
            if (obj?.bool("success") == true && sub != null) ApiResult.Success(sub)
            else ApiResult.Invalid(message = obj?.str("message") ?: "恢复失败")
        }

    override suspend fun renew(serverId: String, id: String, paymentDate: String?, amount: Double?, periodMultiplier: Int, note: String?): ApiResult<Subscription> =
        execute(serverId, "POST", "/api/subscriptions/${enc(id)}/renew", body = buildJsonObject {
            if (paymentDate != null) put("paymentDate", paymentDate)
            if (amount != null) put("amount", amount)
            put("periodMultiplier", periodMultiplier)
            if (!note.isNullOrEmpty()) put("note", note)
        }, write = true) { el ->
            val obj = el as? JsonObject
            val sub = (obj?.get("subscription") as? JsonObject)?.let { decodeSubscription(it) }
            if (obj?.bool("success") == true && sub != null) ApiResult.Success(sub)
            else ApiResult.Invalid(message = obj?.str("message") ?: "续订失败")
        }

    override suspend fun toggleStatus(serverId: String, id: String, isActive: Boolean, deleteConfirmed: Boolean): ApiResult<Unit> =
        execute(serverId, "POST", "/api/subscriptions/${enc(id)}/toggle-status", body = buildJsonObject {
            put("isActive", isActive)
            // Only ever sent true after an explicit user confirmation for the current risk state.
            if (deleteConfirmed) put("deleteConfirmed", true)
        }, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "状态切换失败") else ApiResult.Success(Unit)
        }

    override suspend fun testNotify(serverId: String, id: String): ApiResult<String> =
        execute(serverId, "POST", "/api/subscriptions/${enc(id)}/test-notify", body = buildJsonObject { }, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "测试发送失败")
            else ApiResult.Success(obj?.str("message") ?: "测试通知发送成功")
        }

    override suspend fun acknowledgeRule(serverId: String, subId: String, ruleId: String): ApiResult<Unit> =
        execute(serverId, "POST", "/api/subscriptions/${enc(subId)}/acknowledge/${enc(ruleId)}", body = buildJsonObject { }, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "确认失败") else ApiResult.Success(Unit)
        }

    override suspend fun getReminders(serverId: String, subId: String): ApiResult<List<ReminderRule>> =
        execute(serverId, "GET", "/api/subscriptions/${enc(subId)}/reminders") { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("提醒规则响应格式异常")
            if (obj.bool("success") == false) {
                return@execute ApiResult.Invalid(message = obj.str("message") ?: "读取提醒规则失败")
            }
            val arr = obj["rules"] as? JsonArray ?: return@execute ApiResult.ProtocolError("提醒规则响应缺少 rules 字段")
            val parsed = mutableListOf<ReminderRule>()
            val seenIds = mutableSetOf<String>()
            for (item in arr) {
                val rule = (item as? JsonObject)?.let { parseRule(it) }
                    ?: return@execute ApiResult.ProtocolError("提醒规则列表包含无效条目")
                if (rule.id.isNotBlank() && !seenIds.add(rule.id)) {
                    return@execute ApiResult.ProtocolError("提醒规则列表包含重复 ID: ${rule.id}")
                }
                parsed.add(rule)
            }
            ApiResult.Success(parsed)
        }

    override suspend fun applyPresetReminders(serverId: String, subId: String): ApiResult<Unit> =
        execute(serverId, "POST", "/api/subscriptions/${enc(subId)}/reminders", body = buildJsonObject { put("preset", true) }, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "应用提醒模板失败") else ApiResult.Success(Unit)
        }

    override suspend fun replaceReminders(serverId: String, subId: String, rules: List<ReminderRule>): ApiResult<List<ReminderRule>> =
        execute(serverId, "PUT", "/api/subscriptions/${enc(subId)}/reminders", body = buildJsonObject {
            put("rules", buildJsonArray { rules.forEach { add(json.encodeToJsonElement(ReminderRule.serializer(), it)) } })
        }, write = true) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("保存提醒规则响应格式异常")
            if (obj.bool("success") == false) return@execute ApiResult.Invalid(message = obj.str("message") ?: "保存提醒规则失败")
            val arr = obj["rules"] as? JsonArray ?: return@execute ApiResult.ProtocolError("保存提醒规则响应缺少 rules 字段")
            val parsed = arr.mapNotNull { (it as? JsonObject)?.let { ro -> parseRule(ro) } }
            if (parsed.size != arr.size) return@execute ApiResult.ProtocolError("保存提醒规则响应包含无效条目")
            ApiResult.Success(parsed)
        }

    override suspend fun updateReminderRule(serverId: String, subId: String, ruleId: String, payload: JsonObject): ApiResult<ReminderRule> =
        execute(serverId, "PUT", "/api/subscriptions/${enc(subId)}/reminders/${enc(ruleId)}", body = payload, write = true) { el ->
            val obj = el as? JsonObject
            val rule = (obj?.get("rule") as? JsonObject)?.let { parseRule(it) }
            if (obj?.bool("success") == true && rule != null) ApiResult.Success(rule)
            else ApiResult.Invalid(message = obj?.str("message") ?: "更新提醒规则失败")
        }

    override suspend fun deleteReminderRule(serverId: String, subId: String, ruleId: String): ApiResult<Unit> =
        execute(serverId, "DELETE", "/api/subscriptions/${enc(subId)}/reminders/${enc(ruleId)}", write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "删除提醒规则失败") else ApiResult.Success(Unit)
        }

    override suspend fun createCategory(serverId: String, name: String): ApiResult<Unit> =
        execute(serverId, "POST", "/api/categories", body = buildJsonObject { put("name", name.trim()) }, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "新增分类失败") else ApiResult.Success(Unit)
        }

    override suspend fun updatePayment(serverId: String, subId: String, paymentId: String, payload: JsonObject): ApiResult<Unit> =
        execute(serverId, "PUT", "/api/subscriptions/${enc(subId)}/payments/${enc(paymentId)}", body = payload, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "更新支付记录失败") else ApiResult.Success(Unit)
        }

    override suspend fun deletePayment(serverId: String, subId: String, paymentId: String): ApiResult<Unit> =
        execute(serverId, "DELETE", "/api/subscriptions/${enc(subId)}/payments/${enc(paymentId)}", write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "删除支付记录失败") else ApiResult.Success(Unit)
        }

    override suspend fun getIcon(serverId: String, subId: String): ApiResult<SubscriptionIconState> =
        execute(serverId, "GET", "/api/subscriptions/${enc(subId)}/icon") { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("图标数据格式异常")
            val stateObj = (obj["iconState"] ?: obj["current"] ?: obj) as? JsonObject
            val state = parseIconState(stateObj)
            if (state != null) ApiResult.Success(state) else ApiResult.ProtocolError("图标状态解析失败")
        }

    override suspend fun putIcon(serverId: String, subId: String, expectedRevision: Int, mutationId: String, icon: SubscriptionIconPreference): ApiResult<SubscriptionIconState> {
        val body = buildJsonObject {
            put("expectedRevision", expectedRevision); put("mutationId", mutationId)
            put("icon", buildJsonObject {
                put("v", icon.v); put("mode", icon.mode)
                if (icon.value != null) put("value", icon.value) else put("value", JsonNull)
                if (icon.color != null) put("color", icon.color) else put("color", JsonNull)
            })
        }
        return execute(serverId, "PUT", "/api/subscriptions/${enc(subId)}/icon", body = body, write = true) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("保存图标响应格式异常")
            val state = parseIconState((obj["iconState"] ?: obj["current"] ?: obj) as? JsonObject)
            if (state != null) ApiResult.Success(state) else ApiResult.ProtocolError("保存图标响应格式异常")
        }
    }

    private fun parseRule(el: JsonElement): ReminderRule? {
        return runCatching { json.decodeFromJsonElement(ReminderRule.serializer(), el as JsonObject) }.getOrNull()
    }

    private fun parseIconState(obj: JsonObject?): SubscriptionIconState? {
        if (obj == null) return null
        val revision = obj.int("revision") ?: 0
        if (revision < 0) return null
        val iconObj = obj["icon"] as? JsonObject
        val icon = parseIconPreference(iconObj)
        return SubscriptionIconState(revision, icon, obj.str("updatedAt"), obj.str("updatedBy"))
    }

    private fun parseIconPreference(obj: JsonObject?): SubscriptionIconPreference {
        if (obj == null) return SubscriptionIconPreference()
        val color = obj.str("color")?.takeIf { dev.sqdevs.substracker.domain.logic.isValidIconColorId(it) }
        val v = obj.int("v") ?: 1
        val mode = obj.str("mode") ?: "auto"
        val value = obj.str("value")
        if (v > 1) return SubscriptionIconPreference(v, "auto", null, color)
        val candidate = SubscriptionIconPreference(v, mode, value, color)
        return if (mode == "symbol" && !dev.sqdevs.substracker.domain.logic.isValidIconSymbolId(value)) SubscriptionIconPreference(1, "auto", null, color)
        else if (mode == "character" && value != null && dev.sqdevs.substracker.domain.logic.validateIconCharacter(value) != null) SubscriptionIconPreference(1, "auto", null, color)
        else candidate
    }

    // ---------- Config ----------
    override suspend fun fetchConfig(serverId: String): ApiResult<SafeConfig> = execute(serverId, "GET", "/api/config") { el ->
        val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("配置数据格式异常")
        ApiResult.Success(SafeConfig(obj))
    }

    override suspend fun update(serverId: String, payload: JsonObject): ApiResult<AuthSession?> =
        execute(serverId, "POST", "/api/config", body = payload, write = true) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("保存配置响应格式异常")
            if (obj.bool("success") == false) return@execute ApiResult.Invalid(message = obj.str("message") ?: "保存配置失败")
            val newToken = obj.str("token")
            if (!newToken.isNullOrEmpty()) {
                val rotated = parseSession(obj)
                val current = token(serverId)
                if (current == null || current.token != rotated.token) { if (!sessions.saveSession(serverId, rotated)) return@execute ApiResult.ProtocolError("会话轮换保存失败，请重新登录") }
                ApiResult.Success(rotated)
            } else ApiResult.Success(null)
        }

    override suspend fun testChannel(serverId: String, type: String, overrides: Map<String, Any?>): ApiResult<String> {
        val body = buildJsonObject {
            put("type", type)
            overrides.forEach { (k, v) ->
                when (v) {
                    null -> put(k, JsonNull)
                    is Boolean -> put(k, v)
                    is Number -> put(k, v.toDouble())
                    is String -> put(k, v)
                    else -> put(k, v.toString())
                }
            }
        }
        return execute(serverId, "POST", "/api/test-notification", body = body, write = true) { el ->
            val obj = el as? JsonObject
            if (obj?.bool("success") == false) ApiResult.Invalid(message = obj.str("message") ?: "测试发送失败")
            else ApiResult.Success(obj?.str("message") ?: "测试通知发送成功")
        }
    }

    override suspend fun exportBackup(serverId: String, includeSecrets: Boolean): ApiResult<String> =
        execute(serverId, "GET", "/api/backup", query = mapOf("includeSecrets" to if (includeSecrets) "1" else "0")) { el ->
            if (el is JsonPrimitive && el.isString) ApiResult.Success(el.content)
            else ApiResult.Success(json.encodeToString(JsonElement.serializer(), el))
        }

    override suspend fun importBackup(serverId: String, backup: JsonObject, mode: String, includeSecrets: Boolean): ApiResult<RestoreResult> =
        execute(serverId, "POST", "/api/restore", body = buildJsonObject {
            put("backup", backup); put("mode", mode); put("includeSecrets", includeSecrets)
        }, write = true) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("恢复备份响应格式异常")
            if (obj.bool("success") == false) return@execute ApiResult.Invalid(message = obj.str("message") ?: "恢复失败")
            val stats = obj["stats"] as? JsonObject
            val iconsObj = stats?.get("icons") as? JsonObject
            ApiResult.Success(RestoreResult(
                message = obj.str("message") ?: "恢复完成",
                subscriptions = stats?.int("subscriptions") ?: 0,
                reminderRules = stats?.int("reminderRules") ?: 0,
                categories = stats?.int("categories") ?: 0,
                configRestored = stats?.bool("configRestored") == true,
                secretsApplied = stats?.bool("secretsApplied") == true,
                icons = iconsObj?.let { IconRestoreStats(it.int("applied") ?: 0, it.int("skipped") ?: 0, it.int("conflicts") ?: 0, it.int("failed") ?: 0) },
            ))
        }

    // ---------- Dashboard ----------
    override suspend fun fetchDashboard(serverId: String): ApiResult<DashboardStats> = execute(serverId, "GET", "/api/dashboard/stats") { el ->
        val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("仪表盘数据格式异常")
        if (obj.bool("success") != true) return@execute ApiResult.ProtocolError("仪表盘数据格式异常")
        val data = obj["data"] as? JsonObject ?: return@execute ApiResult.ProtocolError("仪表盘数据格式异常")
        ApiResult.Success(parseDashboard(data))
    }

    private fun parseDashboard(d: JsonObject): DashboardStats {
        fun obj(key: String) = d[key] as? JsonObject ?: JsonObject(emptyMap())
        fun slices(key: String, labelKey: String): List<ExpenseSlice> = (d[key] as? JsonArray)?.mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            val label = o.str(labelKey) ?: o.str("label") ?: "未分类"
            ExpenseSlice(label, o.dbl("amount") ?: 0.0, o.int("percentage") ?: 0)
        } ?: emptyList()
        val monthly = obj("monthlyExpense")
        val yearly = obj("yearlyExpense")
        val recurring = obj("recurringExpense")
        val rates = obj("exchangeRatesMeta")
        val active = obj("activeSubscriptions")
        return DashboardStats(
            monthlyExpense = dev.sqdevs.substracker.domain.model.MonthlyExpense(monthly.dbl("amount") ?: 0.0, monthly.dbl("trend") ?: 0.0, monthly.str("trendDirection") ?: "flat"),
            yearlyExpense = dev.sqdevs.substracker.domain.model.YearlyExpense(yearly.dbl("amount") ?: 0.0, yearly.dbl("monthlyAverage") ?: 0.0),
            recurringExpense = dev.sqdevs.substracker.domain.model.RecurringExpense(recurring.dbl("monthly") ?: 0.0, recurring.dbl("yearly") ?: 0.0, recurring.int("pricedCount") ?: 0),
            exchangeRatesMeta = dev.sqdevs.substracker.domain.model.ExchangeRatesMeta(rates.str("source") ?: "", rates.str("provider"), rates.str("date"), rates.long("updatedAt")),
            activeSubscriptions = dev.sqdevs.substracker.domain.model.ActiveSubscriptionsSummary(active.int("active") ?: 0, active.int("total") ?: 0, active.int("expiringSoon") ?: 0),
            recentPayments = (d["recentPayments"] as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList(),
            upcomingRenewals = (d["upcomingRenewals"] as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList(),
            expenseByType = slices("expenseByType", "type"),
            expenseByCategory = slices("expenseByCategory", "category"),
            schedulerStatus = d["schedulerStatus"] as? JsonObject,
            schedulerStatusHistory = (d["schedulerStatusHistory"] as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList(),
            timezone = d.str("timezone")?.takeIf { it.isNotBlank() } ?: "Asia/Shanghai",
            asOf = d.str("asOf")?.takeIf { it.isNotBlank() },
        )
    }

    // ---------- Logs ----------
    override suspend fun notifyLogs(serverId: String, subId: String?, channel: String?, status: String?, limit: Int, cursor: String?): ApiResult<NotifyLogsPage> =
        execute(serverId, "GET", "/api/notification-logs", query = mapOf(
            "limit" to limit.toString(), "subId" to subId, "channel" to channel, "status" to status, "cursor" to cursor
        )) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("通知日志响应格式异常")
            val logs = (obj["logs"] as? JsonArray)?.mapNotNull { item ->
                val o = item as? JsonObject ?: return@mapNotNull null
                NotifyLogEntry(o.str("key") ?: "", o.str("timestamp") ?: "", o.str("subId") ?: "", o.str("ruleId"),
                    o.str("channel") ?: "", o.str("status") ?: "failed", o.str("title"), o.str("content"), o.str("error"))
            } ?: emptyList()
            ApiResult.Success(NotifyLogsPage(logs, obj.str("cursor"), obj.bool("hasMore") == true, obj.bool("truncated") == true))
        }

    override suspend fun schedulerLogs(serverId: String, limit: Int): ApiResult<List<SchedulerLogEntry>> =
        execute(serverId, "GET", "/api/scheduler-logs", query = mapOf("limit" to limit.toString())) { el ->
            val obj = el as? JsonObject ?: return@execute ApiResult.ProtocolError("调度日志响应格式异常")
            val logs = (obj["logs"] as? JsonArray)?.mapNotNull { item ->
                val o = item as? JsonObject ?: return@mapNotNull null
                val sr = o["sendResult"] as? JsonObject
                SchedulerLogEntry(
                    key = o.str("key") ?: "", startedAt = o.str("startedAt") ?: "", finishedAt = o.str("finishedAt") ?: "",
                    timezone = o.str("timezone") ?: "UTC", currentHour = o.str("currentHour") ?: "",
                    configuredHours = (o["configuredHours"] as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull } ?: emptyList(),
                    inWindow = o.bool("inWindow") == true, checkedCount = o.int("checkedCount") ?: 0,
                    matchedCount = o.int("matchedCount") ?: 0, dedupedCount = o.int("dedupedCount") ?: 0,
                    sentCount = o.int("sentCount") ?: 0, autoRenewedCount = o.int("autoRenewedCount") ?: 0,
                    status = o.str("status") ?: "ok", attempted = sr?.int("attempted"), successCount = sr?.int("successCount"),
                    failedCount = sr?.int("failedCount"), reason = o.str("reason"), extra = o["extra"] as? JsonObject,
                )
            } ?: emptyList()
            ApiResult.Success(logs)
        }

    // ---------- Update gateway ----------
    override suspend fun checkForUpdate(currentVersion: String): ApiResult<AppUpdateInfo> = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url("https://api.github.com/repos/Squarelan/SubsTracker-App/releases/latest")
            .header("Accept", "application/vnd.github+json")
            .header("User-Agent", "SubsTracker-Android-Native")
            .build()
        runCatching { isolatedClient.newCall(request).execute() }.fold(
            onSuccess = { response ->
                response.use {
                    if (!it.isSuccessful) return@use ApiResult.Failure("检查更新失败 (HTTP ${it.code})", it.code)
                    val body = it.body?.string() ?: return@use ApiResult.ProtocolError("更新响应为空")
                    val obj = runCatching { json.parseToJsonElement(body).jsonObject }.getOrNull()
                        ?: return@use ApiResult.ProtocolError("更新响应格式异常")
                    ApiResult.Success(dev.sqdevs.substracker.domain.logic.UpdateParsing.parseGithubRelease(obj, currentVersion))
                }
            },
            onFailure = { ApiResult.Offline },
        )
    }

    private fun enc(s: String): String = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")

    companion object {
        private val JSON_MEDIA = "application/json; charset=utf-8".toMediaType()
    }
}
