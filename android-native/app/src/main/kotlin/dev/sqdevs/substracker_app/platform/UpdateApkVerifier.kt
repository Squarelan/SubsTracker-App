package dev.sqdevs.substracker_app.platform

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

/** Checks package name, monotonic versionCode and signing certificate continuity before install. */
object UpdateApkVerifier {
    fun verify(context: Context, path: String): Result {
        val file = File(path)
        if (!file.isFile) return Result(false, "安装包文件不存在")
        val pm = context.packageManager
        val archive = archiveInfo(pm, path) ?: return Result(false, "无法解析 APK 元数据")
        val current = currentInfo(pm, context.packageName) ?: return Result(false, "无法读取当前应用信息")
        val pkgOk = archive.packageName == context.packageName
        val archiveCode = versionCode(archive)
        val currentCode = versionCode(current)
        val versionOk = archiveCode > currentCode
        val archiveCerts = certs(archive)
        val currentCerts = certs(current)
        val sigOk = archiveCerts.isNotEmpty() && currentCerts.isNotEmpty() && archiveCerts == currentCerts
        val reason = when {
            !pkgOk -> "包名不匹配（${archive.packageName}），已阻止安装"
            !sigOk -> "签名证书与当前已安装版本不一致，禁止直接安装"
            !versionOk -> "安装包版本号（$archiveCode）不高于当前版本（$currentCode），已阻止降级"
            else -> ""
        }
        return Result(pkgOk && sigOk && versionOk, reason, archiveCode, currentCode)
    }

    data class Result(val ok: Boolean, val reason: String, val archiveVersionCode: Long = 0, val currentVersionCode: Long = 0)

    @Suppress("DEPRECATION")
    private fun archiveInfo(pm: PackageManager, path: String): PackageInfo? {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        return runCatching { pm.getPackageArchiveInfo(path, flags) }.getOrNull()
    }

    @Suppress("DEPRECATION")
    private fun currentInfo(pm: PackageManager, pkg: String): PackageInfo? {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        return runCatching { pm.getPackageInfo(pkg, flags) }.getOrNull()
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun certs(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signing = info.signingInfo ?: return emptySet()
            if (signing.hasMultipleSigners()) signing.apkContentsSigners else signing.signingCertificateHistory
        } else info.signatures ?: return emptySet()
        val md = MessageDigest.getInstance("SHA-256")
        return signatures.map { sig -> md.digest(sig.toByteArray()).joinToString("") { "%02x".format(it) } }.toSet()
    }
}
