package dev.sqdevs.substracker_app.journeys

import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Stateful in-memory MockWebServer mirroring iOS e5d42dc makeFixtureHarness and contract JSON seeds.
 * Lives exclusively in androidTest and is never packaged into main or release APKs.
 */
class ParityFixtureServer(
    val serverId: String = "srv-a",
    val fixedNowIso: String = "2026-12-28T05:00:00Z",
    val timezone: String = if (serverId == "srv-b") "UTC" else "Asia/Shanghai",
) : AutoCloseable {
    data class RecordedCall(
        val method: String,
        val path: String,
        val query: String,
        val bodyLength: Int,
        val hasAuth: Boolean,
    )

    val server = MockWebServer()
    val fixedNow: Instant = Instant.parse(fixedNowIso)
    val zone: ZoneId = ZoneId.of(timezone)

    // Scenario toggles
    val modesScenario = AtomicBoolean(false)
    val offline = AtomicBoolean(false)
    val loginMode = AtomicReference("ok") // ok, wrong_password, timeout, unauthorized
    val channelTestFail = AtomicBoolean(false)
    val iconConflictNext = AtomicBoolean(false)
    val remindCase = AtomicReference("default") // default, empty, missing_rules, error, partial_template, envelope_template
    val historyRestoreStatus = AtomicInteger(200) // 200, 409, 410
    val renewUnknownOnce = AtomicBoolean(false)
    val delayMs = AtomicInteger(0)

    private val calls = CopyOnWriteArrayList<RecordedCall>()
    private val lock = Any()
    private val subscriptions = mutableListOf<JSONObject>()
    private val archived = mutableListOf<JSONObject>()
    private val trashed = mutableListOf<JSONObject>()
    private val categories = mutableListOf<String>()
    private val config = JSONObject()
    private val iconStates = mutableMapOf<String, JSONObject>()
    private val seenMutations = mutableMapOf<String, JSONObject>()
    private val reminderStore = mutableMapOf<String, JSONArray>()
    private val notifyLogs = mutableListOf<JSONObject>()
    private val schedulerLogs = mutableListOf<JSONObject>()
    private val tokenSeq = AtomicInteger(1)
    private var serverVersion = "3.2.0"

    init {
        reset()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = handle(request)
        }
    }

    fun start(): String {
        server.start()
        return server.url("/").toString().trimEnd('/')
    }

    override fun close() {
        runCatching { server.shutdown() }
    }

    fun recordedCalls(): List<RecordedCall> = calls.toList()
    fun clearCalls() { calls.clear() }
    fun countCalls(method: String? = null, pathContains: String): Int = calls.count {
        (method == null || it.method.equals(method, true)) && it.path.contains(pathContains)
    }
    fun writeCalls(): List<RecordedCall> = calls.filter { it.method in setOf("POST", "PUT", "PATCH", "DELETE") }

    private fun readAsset(name: String): String {
        val ctx = InstrumentationRegistry.getInstrumentation().context
        return ctx.assets.open("iosref/$name").bufferedReader().use { it.readText() }
    }

    fun reset(withModes: Boolean = modesScenario.get()) {
        modesScenario.set(withModes)
        calls.clear()
        synchronized(lock) {
            subscriptions.clear()
            archived.clear()
            trashed.clear()
            categories.clear()
            iconStates.clear()
            seenMutations.clear()
            reminderStore.clear()
            notifyLogs.clear()
            schedulerLogs.clear()

            val fileName = if (serverId == "srv-b") "bootstrapB.json" else "bootstrapA.json"
            val root = JSONObject(readAsset(fileName))
            val data = root.getJSONObject("data")
            serverVersion = data.optString("version", "3.2.0")

            val cfg = data.optJSONObject("config") ?: JSONObject()
            config.keys().asSequence().toList().forEach { config.remove(it) }
            cfg.keys().forEach { k -> config.put(k, cfg.get(k)) }
            config.put("TIMEZONE", timezone)

            // Default reminder templates from reminder-cases.json when enabled
            val rc = JSONObject(readAsset("reminder-cases.json"))
            config.put("REMINDER_RULE_TEMPLATES", rc.getJSONObject("config").getJSONArray("REMINDER_RULE_TEMPLATES"))

            val cats = data.optJSONArray("categories") ?: JSONArray()
            for (i in 0 until cats.length()) categories.add(cats.getString(i))

            val subs = data.optJSONArray("subscriptions") ?: JSONArray()
            for (i in 0 until subs.length()) {
                val obj = JSONObject(subs.getJSONObject(i).toString())
                if (!obj.has("revision")) obj.put("revision", 1)
                if (!obj.has("lifecycleState")) obj.put("lifecycleState", "normal")
                subscriptions.add(obj)
                val id = obj.getString("id")
                val rules = obj.optJSONArray("reminderRules") ?: JSONArray()
                reminderStore[id] = JSONArray(rules.toString())
            }

            if (withModes && serverId != "srv-b") {
                subscriptions.add(
                    JSONObject().apply {
                        put("id", "sub-once-expired")
                        put("name", "A-一次性过期测试")
                        put("subscriptionMode", "once")
                        put("customType", "活动")
                        put("category", "云服务")
                        put("expiryDate", "2026-12-20T00:00:00Z")
                        put("expiryAction", "auto_delete")
                        put("retentionDays", 7)
                        put("amount", 49.0)
                        put("currency", "CNY")
                        put("isActive", false)
                        put("revision", 3)
                        put("lifecycleState", "normal")
                        put("reminderRules", JSONArray())
                        put("paymentHistory", JSONArray())
                    }
                )
                subscriptions.add(
                    JSONObject().apply {
                        put("id", "sub-lifetime-1")
                        put("name", "A-永久买断工具")
                        put("subscriptionMode", "lifetime")
                        put("customType", "软件")
                        put("category", "AI 工具")
                        put("startDate", "2026-01-15")
                        put("amount", 299.0)
                        put("currency", "CNY")
                        put("isActive", true)
                        put("revision", 2)
                        put("lifecycleState", "normal")
                        put("reminderRules", JSONArray())
                        put("paymentHistory", JSONArray())
                    }
                )
            }

            // Seed history pages (archived + trashed)
            val pages = rc.getJSONArray("pages")
            for (i in 0 until pages.length()) {
                val p = pages.getJSONObject(i)
                val arr = p.getJSONArray("items")
                val state = p.getString("state")
                for (j in 0 until arr.length()) {
                    val item = JSONObject(arr.getJSONObject(j).toString())
                    if (state == "archived") archived.add(item) else trashed.add(item)
                }
            }

            // Seed logs (matching both HttpApi canonical keys and legacy keys)
            notifyLogs.add(
                JSONObject().apply {
                    put("id", "nl-1")
                    put("key", "nl-1")
                    put("subscriptionId", "sub-3")
                    put("subId", "sub-3")
                    put("ruleId", "r-overdue-1")
                    put("title", "A 逾期提醒失败")
                    put("channel", "webhook")
                    put("status", "failed")
                    put("createdAt", "2026-12-28T03:00:00Z")
                    put("timestamp", "2026-12-28T03:00:00Z")
                    put("content", "投递目标 https://api.example.com/hook?token=secret-tok&key=abc 错误: HTTP 502 Bad Gateway {\"token\":\"secret-tok\",\"status\":502}")
                    put("error", "HTTP 502 Bad Gateway {\"token\":\"secret-tok\",\"status\":502}")
                    put("message", "投递目标 https://api.example.com/hook?token=secret-tok&key=abc 错误: HTTP 502 Bad Gateway {\"token\":\"secret-tok\",\"status\":502}")
                }
            )
            notifyLogs.add(
                JSONObject().apply {
                    put("id", "nl-2")
                    put("key", "nl-2")
                    put("subscriptionId", "sub-shared-1")
                    put("subId", "sub-shared-1")
                    put("ruleId", "r1")
                    put("title", "A 到期提醒已发送")
                    put("channel", "bark")
                    put("status", "success")
                    put("createdAt", "2026-12-27T09:00:00Z")
                    put("timestamp", "2026-12-27T09:00:00Z")
                    put("content", "已推送至 Bark")
                    put("message", "已推送至 Bark")
                }
            )
            notifyLogs.add(
                JSONObject().apply {
                    put("id", "nl-3")
                    put("key", "nl-3")
                    put("subscriptionId", "sub-2")
                    put("subId", "sub-2")
                    put("title", "A 续订提醒已发送")
                    put("channel", "telegram")
                    put("status", "success")
                    put("createdAt", "2026-12-26T09:00:00Z")
                    put("timestamp", "2026-12-26T09:00:00Z")
                    put("content", "Telegram 送达")
                    put("message", "Telegram 送达")
                }
            )
            schedulerLogs.add(
                JSONObject().apply {
                    put("id", "sl-1")
                    put("key", "sl-1")
                    put("runAt", "2026-12-28T05:00:00Z")
                    put("startedAt", "2026-12-28T05:00:00Z")
                    put("finishedAt", "2026-12-28T05:00:01Z")
                    put("timezone", "Asia/Shanghai")
                    put("currentHour", "13:00")
                    put("configuredHours", JSONArray(listOf("09:00", "18:00")))
                    put("inWindow", true)
                    put("status", "ok")
                    put("checkedCount", subscriptions.count { it.optBoolean("isActive", true) })
                    put("matchedCount", 3)
                    put("dedupedCount", 0)
                    put("autoRenewedCount", 1)
                    put("sentCount", 2)
                    put("failedCount", 1)
                    put("sendResult", JSONObject().put("attempted", 3).put("successCount", 2).put("failedCount", 1))
                    put("durationMs", 142)
                    put("reason", "定期检查完成")
                    put("summary", "检查活跃订阅并完成调度")
                }
            )
        }
    }

    private fun json(code: Int, body: JSONObject): MockResponse =
        MockResponse().setResponseCode(code)
            .setHeader("Content-Type", "application/json")
            .setBody(body.toString())

    private fun handle(req: RecordedRequest): MockResponse {
        val rawPath = req.requestUrl?.encodedPath ?: req.path ?: "/"
        val query = req.requestUrl?.encodedQuery ?: ""
        val method = req.method ?: "GET"
        val bodyStr = req.body.readUtf8()
        calls.add(RecordedCall(method, rawPath, query, bodyStr.length, !req.getHeader("Authorization").isNullOrBlank()))

        val d = delayMs.get()
        if (d > 0) Thread.sleep(d.toLong())
        if (offline.get()) {
            return MockResponse().setResponseCode(503)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"success":false,"message":"offline"}""")
        }

        val reqBody = if (bodyStr.isNotBlank()) runCatching { JSONObject(bodyStr) }.getOrNull() else null

        // Auth
        if (rawPath.endsWith("/api/login") && method == "POST") {
            return when (loginMode.get()) {
                "wrong_password" -> json(401, JSONObject().put("success", false).put("message", "用户名或密码错误"))
                "timeout" -> {
                    Thread.sleep(6000)
                    json(504, JSONObject().put("success", false).put("message", "请求超时"))
                }
                else -> json(200, JSONObject().put("success", true).put("token", "tok-${serverId}-${tokenSeq.getAndIncrement()}").put("expiresInSeconds", 2592000))
            }
        }
        if (rawPath.endsWith("/api/auth/refresh")) {
            return if (loginMode.get() == "unauthorized") json(401, JSONObject().put("success", false))
            else json(200, JSONObject().put("success", true).put("token", "tok-ref-${tokenSeq.getAndIncrement()}").put("expiresInSeconds", 2592000))
        }
        if (rawPath.endsWith("/api/version")) {
            return json(200, JSONObject().put("success", true).put("version", serverVersion))
        }
        if (rawPath.endsWith("/api/mobile/bootstrap") && method == "GET") {
            return synchronized(lock) { buildBootstrapResponse() }
        }
        if (rawPath.endsWith("/api/dashboard/stats") && method == "GET") {
            return synchronized(lock) { buildDashboardResponse() }
        }
        if (rawPath.endsWith("/api/config")) {
            return synchronized(lock) {
                if (method == "GET") {
                    val rc = JSONObject(readAsset("reminder-cases.json"))
                    val outCfg = when (remindCase.get()) {
                        "partial_template" -> JSONObject(rc.getJSONObject("partial").toString())
                        "envelope_template" -> JSONObject(rc.getJSONObject("envelope").toString())
                        else -> JSONObject(config.toString())
                    }
                    if (remindCase.get() == "envelope_template") {
                        json(200, outCfg)
                    } else {
                        json(200, JSONObject().put("success", true).put("config", outCfg))
                    }
                } else {
                    reqBody?.keys()?.forEach { k -> config.put(k, reqBody.get(k)) }
                    json(200, JSONObject().put("success", true).put("config", JSONObject(config.toString())))
                }
            }
        }
        if (rawPath.endsWith("/api/categories") && method == "POST") {
            val name = reqBody?.optString("name")?.trim().orEmpty()
            if (name.isEmpty()) return json(400, JSONObject().put("success", false).put("message", "分类名不能为空"))
            synchronized(lock) { if (name !in categories) categories.add(name) }
            return json(200, JSONObject().put("success", true).put("categories", JSONArray(categories)))
        }
        if (rawPath.endsWith("/api/notifications/test") && method == "POST") {
            return if (channelTestFail.get()) {
                json(502, JSONObject().put("success", false).put("message", "渠道验证失败：HTTP 502"))
            } else {
                json(200, JSONObject().put("success", true).put("message", "测试通知已发送"))
            }
        }
        if ((rawPath.endsWith("/api/notification-logs") || rawPath.endsWith("/api/logs/notifications")) && method == "GET") {
            val channel = req.requestUrl?.queryParameter("channel")
            val status = req.requestUrl?.queryParameter("status")
            val subId = req.requestUrl?.queryParameter("subscriptionId")
            val cursor = req.requestUrl?.queryParameter("cursor")
            return synchronized(lock) {
                val filtered = notifyLogs.filter { e ->
                    (channel.isNullOrBlank() || e.optString("channel") == channel) &&
                        (status.isNullOrBlank() || e.optString("status") == status) &&
                        (subId.isNullOrBlank() || e.optString("subscriptionId") == subId)
                }
                val start = cursor?.toIntOrNull() ?: 0
                val pageSize = 2
                val slice = filtered.drop(start).take(pageSize)
                val next = if (start + pageSize < filtered.size) (start + pageSize).toString() else JSONObject.NULL
                json(200, JSONObject().put("success", true).put("logs", JSONArray(slice)).put("cursor", next).put("truncated", false))
            }
        }
        if ((rawPath.endsWith("/api/scheduler-logs") || rawPath.endsWith("/api/logs/scheduler")) && method == "GET") {
            return synchronized(lock) {
                json(200, JSONObject().put("success", true).put("logs", JSONArray(schedulerLogs)))
            }
        }
        if ((rawPath.endsWith("/api/subscription-history") || rawPath.endsWith("/api/subscriptions/history")) && method == "GET") {
            val state = req.requestUrl?.queryParameter("state") ?: "trashed"
            val q = req.requestUrl?.queryParameter("q")?.trim()?.lowercase().orEmpty()
            val cursor = req.requestUrl?.queryParameter("cursor")
            return synchronized(lock) {
                val source = if (state == "archived") archived else trashed
                val filtered = source.filter { item ->
                    q.isEmpty() || item.optString("name").lowercase().contains(q)
                }
                val start = cursor?.toIntOrNull() ?: 0
                val pageSize = 2
                val slice = filtered.drop(start).take(pageSize)
                val next = if (start + pageSize < filtered.size) (start + pageSize).toString() else JSONObject.NULL
                json(200, JSONObject().put("success", true).put("state", state).put("items", JSONArray(slice)).put("nextCursor", next))
            }
        }

        // Subscription routes
        val subRegex = Regex("/api/subscriptions/([^/]+)(?:/(.*))?$")
        val match = subRegex.find(rawPath)
        if (match != null) {
            val id = java.net.URLDecoder.decode(match.groupValues[1], "UTF-8")
            val rest = match.groupValues[2]
            return handleSubscription(id, rest, method, reqBody)
        }
        if (rawPath.endsWith("/api/subscriptions") && method == "POST") {
            return synchronized(lock) {
                val id = "sub-new-${UUID.randomUUID().toString().take(8)}"
                val created = JSONObject(reqBody?.toString() ?: "{}").apply {
                    put("id", id)
                    put("revision", 1)
                    put("lifecycleState", "normal")
                    if (!has("isActive")) put("isActive", true)
                    if (!has("subscriptionMode")) put("subscriptionMode", "cycle")
                    if (!has("paymentHistory")) put("paymentHistory", JSONArray())
                    if (!has("reminderRules")) put("reminderRules", JSONArray())
                }
                subscriptions.add(0, created)
                reminderStore[id] = JSONArray(created.optJSONArray("reminderRules")?.toString() ?: "[]")
                json(201, JSONObject().put("success", true).put("subscription", created))
            }
        }
        return json(200, JSONObject().put("success", true))
    }

    private fun handleSubscription(id: String, rest: String, method: String, body: JSONObject?): MockResponse {
        synchronized(lock) {
            // Restore from history
            if (rest == "restore" && method == "POST") {
                val st = historyRestoreStatus.get()
                if (st != 200) {
                    return json(st, JSONObject().put("success", false).put("message", if (st == 410) "已过期无法恢复" else "版本冲突"))
                }
                val fromArch = archived.indexOfFirst { it.optString("id") == id }
                val fromTrash = trashed.indexOfFirst { it.optString("id") == id }
                val item = when {
                    fromArch >= 0 -> archived.removeAt(fromArch)
                    fromTrash >= 0 -> trashed.removeAt(fromTrash)
                    else -> return json(404, JSONObject().put("success", false).put("message", "记录不存在"))
                }
                item.put("lifecycleState", "normal").put("isActive", true).put("revision", item.optInt("revision", 1) + 1)
                subscriptions.add(0, item)
                return json(200, JSONObject().put("success", true).put("subscription", item))
            }

            val idx = subscriptions.indexOfFirst { it.optString("id") == id }
            if (idx < 0 && rest != "icon") {
                return json(404, JSONObject().put("success", false).put("message", "订阅不存在"))
            }
            val sub = if (idx >= 0) subscriptions[idx] else JSONObject().put("id", id)

            // Icon endpoint
            if (rest == "icon") {
                if (method == "GET") {
                    val state = iconStates[id] ?: JSONObject().put("revision", sub.optInt("revision", 1)).put("icon", JSONObject().put("v", 1).put("mode", "auto"))
                    return json(200, JSONObject().put("success", true).put("iconState", state))
                }
                if (method == "PUT") {
                    val mutationId = body?.optString("mutationId").orEmpty()
                    if (mutationId.isNotBlank() && seenMutations.containsKey(mutationId)) {
                        return json(200, JSONObject().put("success", true).put("iconState", seenMutations[mutationId]))
                    }
                    val current = iconStates[id] ?: JSONObject().put("revision", sub.optInt("revision", 1)).put("icon", JSONObject().put("v", 1).put("mode", "auto"))
                    val currentRev = current.optInt("revision", 1)
                    val expected = body?.optInt("expectedRevision", currentRev) ?: currentRev
                    if (iconConflictNext.getAndSet(false) || expected != currentRev) {
                        val serverState = JSONObject().put("revision", currentRev + 1).put("icon", JSONObject().put("v", 1).put("mode", "symbol").put("value", "cloud").put("color", "blue"))
                        iconStates[id] = serverState
                        return json(409, JSONObject().put("success", false).put("message", "图标版本冲突").put("iconState", serverState))
                    }
                    val newState = JSONObject().put("revision", currentRev + 1).put("icon", body?.optJSONObject("icon") ?: JSONObject().put("v", 1).put("mode", "auto"))
                    iconStates[id] = newState
                    if (mutationId.isNotBlank()) seenMutations[mutationId] = newState
                    sub.put("iconState", newState)
                    return json(200, JSONObject().put("success", true).put("iconState", newState))
                }
            }

            // Reminders
            if (rest == "reminders") {
                return when (method) {
                    "GET" -> {
                        when (remindCase.get()) {
                            "error" -> json(500, JSONObject().put("success", false).put("message", "提醒规则读取失败"))
                            "missing_rules" -> json(200, JSONObject().put("success", true))
                            "empty" -> json(200, JSONObject().put("success", true).put("rules", JSONArray()))
                            else -> json(200, JSONObject().put("success", true).put("rules", JSONArray((reminderStore[id] ?: JSONArray()).toString())))
                        }
                    }
                    "PUT" -> {
                        val rules = body?.optJSONArray("rules") ?: JSONArray()
                        reminderStore[id] = JSONArray(rules.toString())
                        sub.put("reminderRules", JSONArray(rules.toString()))
                        json(200, JSONObject().put("success", true).put("rules", JSONArray(rules.toString())))
                    }
                    "POST" -> {
                        val preset = JSONArray().apply {
                            put(JSONObject().put("id", "pre-7").put("type", "before_expiry").put("value", 7).put("unit", "days").put("matchMode", "exact").put("isEnabled", true))
                            put(JSONObject().put("id", "pre-3").put("type", "before_expiry").put("value", 3).put("unit", "days").put("matchMode", "exact").put("isEnabled", true))
                            put(JSONObject().put("id", "pre-1").put("type", "before_expiry").put("value", 1).put("unit", "days").put("matchMode", "exact").put("isEnabled", true))
                            put(JSONObject().put("id", "pre-0").put("type", "on_expiry").put("value", 0).put("unit", "days").put("matchMode", "exact").put("isEnabled", true))
                        }
                        reminderStore[id] = preset
                        sub.put("reminderRules", preset)
                        json(200, JSONObject().put("success", true).put("rules", preset))
                    }
                    else -> json(405, JSONObject().put("success", false))
                }
            }
            if (rest.startsWith("acknowledge/") && method == "POST") {
                val ruleId = rest.removePrefix("acknowledge/")
                val arr = reminderStore[id] ?: JSONArray()
                for (i in 0 until arr.length()) {
                    val r = arr.getJSONObject(i)
                    if (r.optString("id") == ruleId) r.put("acknowledgedAt", fixedNowIso)
                }
                sub.put("reminderRules", arr)
                return json(200, JSONObject().put("success", true))
            }

            if (rest == "renew" && method == "POST") {
                if (renewUnknownOnce.getAndSet(false)) {
                    return json(504, JSONObject().put("success", false).put("message", "gateway timeout"))
                }
                val mult = (body?.optInt("multiplier", 1) ?: 1).coerceAtLeast(1)
                val unit = sub.optString("periodUnit", "month")
                val valNum = sub.optInt("periodValue", 1).coerceAtLeast(1)
                val curDate = runCatching { LocalDate.parse(sub.optString("expiryDate").take(10)) }.getOrDefault(fixedNow.atZone(zone).toLocalDate())
                val nextDate = when (unit) {
                    "day" -> curDate.plusDays((valNum * mult).toLong())
                    "year" -> curDate.plusYears((valNum * mult).toLong())
                    else -> curDate.plusMonths((valNum * mult).toLong())
                }
                sub.put("expiryDate", "${nextDate}T00:00:00Z")
                sub.put("revision", sub.optInt("revision", 1) + 1)
                val hist = sub.optJSONArray("paymentHistory") ?: JSONArray()
                val pay = JSONObject().apply {
                    put("id", "pay-${UUID.randomUUID().toString().take(6)}")
                    put("date", body?.optString("paymentDate")?.takeIf { it.isNotBlank() } ?: fixedNow.atZone(zone).toLocalDate().toString())
                    put("amount", body?.optDouble("amount", sub.optDouble("amount", 0.0)) ?: sub.optDouble("amount", 0.0))
                    put("currency", sub.optString("currency", "CNY"))
                    put("type", "renew")
                    put("note", body?.optString("note", "手动续订") ?: "手动续订")
                }
                hist.put(pay)
                sub.put("paymentHistory", hist)
                return json(200, JSONObject().put("success", true).put("subscription", sub))
            }

            if (rest == "toggle-status" && method == "POST") {
                val active = body?.optBoolean("isActive", true) ?: true
                sub.put("isActive", active)
                sub.put("revision", sub.optInt("revision", 1) + 1)
                return json(200, JSONObject().put("success", true))
            }

            if (rest == "test-notify" && method == "POST") {
                return json(200, JSONObject().put("success", true).put("message", "已发送测试通知"))
            }

            if (rest.startsWith("payments/")) {
                val pid = rest.removePrefix("payments/")
                val hist = sub.optJSONArray("paymentHistory") ?: JSONArray()
                if (method == "DELETE") {
                    val kept = JSONArray()
                    for (i in 0 until hist.length()) {
                        val p = hist.getJSONObject(i)
                        if (p.optString("id") != pid) kept.put(p)
                    }
                    sub.put("paymentHistory", kept)
                    return json(200, JSONObject().put("success", true))
                }
                if (method == "PUT") {
                    for (i in 0 until hist.length()) {
                        val p = hist.getJSONObject(i)
                        if (p.optString("id") == pid) {
                            body?.keys()?.forEach { k -> p.put(k, body.get(k)) }
                        }
                    }
                    sub.put("paymentHistory", hist)
                    return json(200, JSONObject().put("success", true))
                }
            }

            // Detail / Update / Delete
            if (rest.isEmpty()) {
                return when (method) {
                    "GET" -> json(200, JSONObject().put("success", true).put("subscription", JSONObject(sub.toString())))
                    "PUT", "PATCH" -> {
                        body?.keys()?.forEach { k -> sub.put(k, body.get(k)) }
                        sub.put("revision", sub.optInt("revision", 1) + 1)
                        json(200, JSONObject().put("success", true).put("subscription", JSONObject(sub.toString())))
                    }
                    "DELETE" -> {
                        val removed = subscriptions.removeAt(idx)
                        removed.put("lifecycleState", "trashed").put("isActive", false)
                        trashed.add(0, removed)
                        json(200, JSONObject().put("success", true))
                    }
                    else -> json(405, JSONObject().put("success", false))
                }
            }
            return json(200, JSONObject().put("success", true))
        }
    }

    private fun buildBootstrapResponse(): MockResponse {
        val data = JSONObject().apply {
            put("version", serverVersion)
            put("serverTime", fixedNowIso)
            put("timezone", timezone)
            put("config", JSONObject(config.toString()))
            put("categories", JSONArray(categories))
            put("subscriptions", JSONArray(subscriptions.map { JSONObject(it.toString()) }))
            if (modesScenario.get()) {
                put("subscriptionModesCapability", JSONObject().apply {
                    put("supported", true)
                    put("modes", JSONArray(listOf("cycle", "reset", "once", "lifetime")))
                    put("expiryActions", JSONArray(listOf("keep", "archive", "auto_delete")))
                })
            }
        }
        return json(200, JSONObject().put("success", true).put("data", data))
    }

    private fun buildDashboardResponse(): MockResponse {
        val today = fixedNow.atZone(zone).toLocalDate()
        val activeSubs = subscriptions.filter { it.optBoolean("isActive", true) }
        val upcoming = JSONArray()
        activeSubs.forEach { s ->
            val expRaw = s.optString("expiryDate")
            if (expRaw.isNotBlank() && s.optString("subscriptionMode") != "lifetime") {
                val exp = runCatching { LocalDate.parse(expRaw.take(10)) }.getOrNull()
                if (exp != null) {
                    val days = ChronoUnit.DAYS.between(today, exp).toInt()
                    if (days in 0..7) {
                        val amt = if (s.has("amount") && !s.isNull("amount")) s.optDouble("amount") else null
                        upcoming.put(JSONObject().apply {
                            put("subscriptionId", s.getString("id"))
                            put("name", s.getString("name"))
                            put("renewalDate", expRaw)
                            put("daysUntilRenewal", days)
                            put("amount", amt ?: 0.0)
                            put("priceState", when {
                                amt == null -> "unpriced"
                                amt == 0.0 -> "zero"
                                else -> "priced"
                            })
                            put("currency", s.optString("currency", "CNY"))
                            put("customType", s.optString("customType", ""))
                        })
                    }
                }
            }
        }

        val seedFile = if (serverId == "srv-b") "dashboardB.json" else "dashboardA.json"
        val dash = JSONObject(readAsset(seedFile)).getJSONObject("data")
        dash.put("asOf", fixedNowIso)
        dash.put("timezone", timezone)
        dash.put("upcomingRenewals", upcoming)
        dash.getJSONObject("activeSubscriptions").apply {
            put("active", activeSubs.size)
            put("total", subscriptions.size)
            put("expiringSoon", upcoming.length())
        }
        return json(200, JSONObject().put("success", true).put("data", dash))
    }
}
