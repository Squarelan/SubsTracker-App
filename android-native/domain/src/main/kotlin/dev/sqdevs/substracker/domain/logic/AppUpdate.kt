package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.AppUpdateInfo
import dev.sqdevs.substracker.domain.model.ReleaseAsset
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

data class AppVersion(val major: Int, val minor: Int, val patch: Int, val preRelease: String = "") : Comparable<AppVersion> {
    val isPreRelease: Boolean get() = preRelease.isNotEmpty()
    override fun compareTo(other: AppVersion): Int {
        if (major != other.major) return major.compareTo(other.major)
        if (minor != other.minor) return minor.compareTo(other.minor)
        if (patch != other.patch) return patch.compareTo(other.patch)
        if (!isPreRelease && !other.isPreRelease) return 0
        if (!isPreRelease && other.isPreRelease) return 1
        if (isPreRelease && !other.isPreRelease) return -1
        val a = preRelease.split('.')
        val b = other.preRelease.split('.')
        for (i in 0 until maxOf(a.size, b.size)) {
            if (i >= a.size) return -1
            if (i >= b.size) return 1
            val an = a[i].toIntOrNull(); val bn = b[i].toIntOrNull()
            val cmp = if (an != null && bn != null) an.compareTo(bn) else a[i].compareTo(b[i])
            if (cmp != 0) return cmp
        }
        return 0
    }
    override fun toString() = if (isPreRelease) "$major.$minor.$patch-$preRelease" else "$major.$minor.$patch"
    companion object {
        fun parse(raw: String): AppVersion {
            val cleaned = raw.trim().replace(Regex("^[vV]"), "")
            val withoutBuild = cleaned.substringBefore('+')
            val dash = withoutBuild.indexOf('-')
            val core = if (dash >= 0) withoutBuild.substring(0, dash) else withoutBuild
            val pre = if (dash >= 0) withoutBuild.substring(dash + 1) else ""
            val parts = core.split('.')
            fun p(i: Int) = parts.getOrNull(i)?.trim()?.toIntOrNull() ?: 0
            return AppVersion(p(0), p(1), p(2), pre.trim())
        }
    }
}

object UpdateParsing {
    fun parseGithubRelease(json: JsonObject, currentVersion: String): AppUpdateInfo {
        val tag = json["tag_name"]?.jsonPrimitive?.contentOrNull ?: ""
        val latest = AppVersion.parse(tag)
        val current = AppVersion.parse(currentVersion)
        val assets = (json["assets"] as? kotlinx.serialization.json.JsonArray)?.mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            val name = o["name"]?.jsonPrimitive?.contentOrNull ?: ""
            val url = o["browser_download_url"]?.jsonPrimitive?.contentOrNull ?: ""
            if (name.isEmpty() || url.isEmpty()) null else ReleaseAsset(name, url, o["size"]?.jsonPrimitive?.longOrNull ?: 0L)
        } ?: emptyList()
        return AppUpdateInfo(
            currentVersion = current.toString(), latestVersion = latest.toString(),
            hasUpdate = latest > current,
            releaseTitle = json["name"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() } ?: tag,
            releaseNotes = json["body"]?.jsonPrimitive?.contentOrNull?.trim() ?: "",
            releaseUrl = json["html_url"]?.jsonPrimitive?.contentOrNull ?: "",
            assets = assets,
        )
    }

    fun parseSha256ForAsset(content: String, assetName: String): String? {
        val target = assetName.trim().lowercase()
        val regex = Regex("^([0-9a-fA-F]{64})\\s+\\*?(.+)$")
        for (line in content.lines()) {
            val m = regex.matchEntire(line.trim()) ?: continue
            val name = m.groupValues[2].trim().lowercase()
            if (name == target || name.endsWith("/$target")) return m.groupValues[1].lowercase()
        }
        return null
    }
}

fun AppUpdateInfo.recommendedAsset(supportedAbis: List<String>): ReleaseAsset? {
    if (assets.isEmpty()) return null
    val arm64 = supportedAbis.any { it.equals("arm64-v8a", true) }
    if (arm64) assets.firstOrNull { it.name.lowercase().contains("arm64-v8a.apk") }?.let { return it }
    assets.firstOrNull { it.name.lowercase().contains("universal.apk") }?.let { return it }
    return if (arm64) assets.firstOrNull { it.name.lowercase().endsWith(".apk") }
    else assets.firstOrNull { it.name.lowercase().endsWith(".apk") && !it.name.lowercase().contains("arm64") }
}
